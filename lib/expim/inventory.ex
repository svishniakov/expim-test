defmodule Expim.Inventory do
  @moduledoc false

  import Ecto.Query

  alias Expim.{Analysis, Clock, DemoData, Forecast, Format, Receipt, Repo}

  @topic "expim:state"

  def topic, do: @topic

  def broadcast_change do
    Phoenix.PubSub.broadcast(Expim.PubSub, @topic, {:inventory_changed})
  end

  def demo_fingerprint(products \\ DemoData.products()) do
    stocks = base_stocks(products)
    payload = build_payload(stocks, products)

    :crypto.hash(:sha256, :erlang.term_to_binary(payload, [:deterministic]))
    |> Base.encode16(case: :lower)
  end

  def state_key_for(receipts) do
    signature =
      receipts
      |> Enum.sort_by(& &1.id)
      |> Enum.map(fn receipt ->
        "#{receipt.id}:#{receipt.product_id}:#{receipt.qty}"
      end)
      |> Enum.join(",")

    :crypto.hash(:sha256, demo_fingerprint() <> "|" <> signature)
    |> Base.encode16(case: :lower)
  end

  def base_stocks(products \\ DemoData.products()) do
    Map.new(products, fn product -> {product.id, Forecast.base_stock(product)} end)
  end

  def stocks_for(receipts) do
    Enum.reduce(receipts, base_stocks(), fn receipt, acc ->
      Map.update!(acc, receipt.product_id, &(&1 + receipt.qty))
    end)
  end

  def build_payload(stocks, products \\ DemoData.products()) do
    payload_products =
      Enum.map(products, fn product ->
        stock = Map.fetch!(stocks, product.id)
        stats = Forecast.stats(product)
        selected = Forecast.selected(product, stock)
        scenarios = Forecast.scenarios(product, stock)

        %{
          "id" => product.id,
          "name" => product.name,
          "sales" => %{
            "previous_period" => %{
              "from" => "28.10",
              "to" => "24.11",
              "days" => 28,
              "total" => stats.previous_total,
              "ozon" => stats.previous_ozon,
              "wildberries" => stats.previous_wb,
              "avg_daily" => clean_number(stats.avg_previous),
              "typical_day" => %{
                "ozon" => clean_number(stats.previous_typical_ozon),
                "wildberries" => clean_number(stats.previous_typical_wb),
                "total" => clean_number(stats.previous_typical_total)
              }
            },
            "current_period" => %{
              "from" => "25.11",
              "to" => "22.12",
              "days" => 28,
              "total" => stats.current_total,
              "ozon" => stats.current_ozon,
              "wildberries" => stats.current_wb,
              "avg_daily" => clean_number(stats.avg_current),
              "typical_day" => %{
                "ozon" => clean_number(stats.typical_ozon),
                "wildberries" => clean_number(stats.typical_wb),
                "total" => clean_number(stats.typical_total)
              }
            },
            "weekly_dynamics" =>
              Enum.map(stats.weekly_dynamics, fn week ->
                %{
                  "week" => week.week,
                  "from" => week.from,
                  "to" => week.to,
                  "total" => week.total,
                  "avg_daily" => clean_number(week.avg_daily),
                  "ozon" => week.ozon,
                  "wildberries" => week.wildberries
                }
              end),
            "promo" => promo_payload(product),
            "season_comparison" => product.past_season,
            "season_available" => product.season_available
          },
          "stock" => stock,
          "purchases" => %{
            "opening_stock" => product.opening,
            "opening_date" => "25.11",
            "received" => product.received,
            "received_date" => product.received_date,
            "received_order_date" => product.received_order_date,
            "sold" => stats.current_total,
            "as_of" => "23.12",
            "order_in_transit" => product.transit,
            "transit_order_date" => product.transit_order_date,
            "transit_arrival" => "07.01.2027",
            "planned_delivery" => "Утром 07.01.2027",
            "transfer_terms" =>
              "Досрочная доставка требует согласия поставщика и уменьшает январскую партию на то же количество."
          },
          "margin_per_unit" => product.margin,
          "forecast" => %{
            "risk_scenario" => selected.id,
            "selected" => scenario_payload(selected),
            "scenarios" => Enum.map(scenarios, &scenario_payload/1)
          }
        }
      end)

    %{
      "as_of" => "23.12.2026",
      "forecast_until" => "07.01.2027",
      "products" => payload_products
    }
  end

  def create_receipt(product_id, qty, operation_key) do
    cond do
      not is_integer(qty) or qty <= 0 ->
        {:error, :invalid_quantity}

      is_nil(DemoData.product(product_id)) ->
        {:error, :unknown_product}

      not is_binary(operation_key) or String.trim(operation_key) == "" ->
        {:error, :invalid_operation}

      true ->
        transaction(fn ->
          case Repo.get_by(Receipt, operation_key: operation_key) do
            %Receipt{} = existing ->
              analysis = Repo.get(Analysis, existing.analysis_id)
              {:existing, existing, analysis}

            nil ->
              insert_new_receipt(product_id, qty, operation_key)
          end
        end)
        |> case do
          {:ok, {:created, receipt, analysis}} ->
            if analysis && analysis.status == "pending" do
              Expim.Analyst.enqueue(analysis.id)
            end

            analysis = refresh_analysis(analysis)
            broadcast_change()
            {:ok, %{receipt: receipt, analysis: analysis, existing: false}}

          {:ok, {:existing, receipt, analysis}} ->
            {:ok, %{receipt: receipt, analysis: analysis, existing: true}}

          {:error, _reason} ->
            {:error, :storage}
        end
    end
  end

  defp insert_new_receipt(product_id, qty, operation_key) do
    now = Clock.now()
    analysis_id = Ecto.UUID.generate()

    receipt_changeset =
      Receipt.changeset(%Receipt{}, %{
        product_id: product_id,
        qty: qty,
        operation_key: operation_key,
        analysis_id: analysis_id
      })

    case Repo.insert(receipt_changeset) do
      {:ok, receipt} ->
        if fault_mode() == "receipt_write" do
          Repo.rollback(:storage)
        end

        receipts = Repo.all(from r in Receipt, order_by: [asc: r.id])
        stocks = stocks_for(receipts)
        payload = build_payload(stocks)
        state_key = state_key_for(receipts)

        analysis =
          "receipt"
          |> analysis_attrs(state_key, stocks, payload, receipt, now)
          |> Map.put(:id, analysis_id)
          |> then(&Analysis.changeset(%Analysis{}, &1))
          |> Repo.insert!()

        {:created, receipt, analysis}

      {:error, %Ecto.Changeset{} = changeset} ->
        if Keyword.has_key?(changeset.errors, :operation_key) do
          case Repo.get_by(Receipt, operation_key: operation_key) do
            %Receipt{} = existing ->
              {:existing, existing, Repo.get(Analysis, existing.analysis_id)}

            nil ->
              Repo.rollback(:storage)
          end
        else
          Repo.rollback(:storage)
        end
    end
  end

  def restore_demo do
    transaction(fn ->
      Repo.delete_all(from a in Analysis, where: a.kind == "receipt")
      Repo.delete_all(Receipt)

      if fault_mode() == "restore_write" do
        Repo.rollback(:storage)
      end

      now = Clock.now()
      receipts = []
      stocks = stocks_for(receipts)
      payload = build_payload(stocks)
      state_key = state_key_for(receipts)

      existing =
        Repo.one(
          from a in Analysis,
            where:
              a.state_key == ^state_key and a.kind == "baseline" and
                a.status in ["pending", "ready"],
            order_by: [desc: a.requested_at, desc: a.inserted_at, desc: a.id],
            limit: 1
        )

      if existing do
        {:existing, existing}
      else
        analysis =
          "baseline"
          |> analysis_attrs(state_key, stocks, payload, nil, now)
          |> then(&Analysis.changeset(%Analysis{}, &1))
          |> Repo.insert!()

        {:created, analysis}
      end
    end)
    |> case do
      {:ok, {:created, analysis}} ->
        if analysis.status == "pending", do: Expim.Analyst.enqueue(analysis.id)
        analysis = refresh_analysis(analysis)
        broadcast_change()
        {:ok, %{analysis: analysis, created: true}}

      {:ok, {:existing, analysis}} ->
        broadcast_change()
        {:ok, %{analysis: analysis, created: false}}

      {:error, _reason} ->
        {:error, :storage}
    end
  end

  def bootstrap do
    transaction(fn ->
      now = Clock.now()

      Repo.update_all(
        from(a in Analysis, where: a.status == "pending"),
        set: [status: "interrupted", completed_at: now, error: "interrupted"]
      )

      receipts = Repo.all(from r in Receipt, order_by: [asc: r.id])
      stocks = stocks_for(receipts)
      payload = build_payload(stocks)
      state_key = state_key_for(receipts)

      ready =
        Repo.one(
          from a in Analysis,
            where: a.state_key == ^state_key and a.status == "ready",
            order_by: [desc: a.requested_at, desc: a.inserted_at, desc: a.id],
            limit: 1
        )

      if ready do
        {:existing, ready}
      else
        latest_receipt = List.last(receipts)

        {kind, receipt} =
          if latest_receipt, do: {"receipt", latest_receipt}, else: {"baseline", nil}

        analysis =
          kind
          |> analysis_attrs(state_key, stocks, payload, receipt, now)
          |> then(&Analysis.changeset(%Analysis{}, &1))
          |> Repo.insert!()

        {:created, analysis}
      end
    end)
    |> case do
      {:ok, {:created, analysis}} ->
        if analysis.status == "pending", do: Expim.Analyst.enqueue(analysis.id)
        analysis = refresh_analysis(analysis)
        broadcast_change()
        {:ok, %{analysis: analysis, created: true}}

      {:ok, {:existing, analysis}} ->
        {:ok, %{analysis: analysis, created: false}}

      {:error, _reason} ->
        {:error, :storage}
    end
  end

  def snapshot do
    receipts_desc = Repo.all(from r in Receipt, order_by: [desc: r.id])
    receipts_asc = Enum.reverse(receipts_desc)
    stocks = stocks_for(receipts_asc)
    state_key = state_key_for(receipts_asc)

    products =
      Enum.map(DemoData.products(), fn product ->
        stock = Map.fetch!(stocks, product.id)
        base = Forecast.base_stock(product)
        product_receipts = Enum.filter(receipts_desc, &(&1.product_id == product.id))
        scenarios = Forecast.scenarios(product, stock)
        selected = Forecast.selected(product, stock)

        Map.merge(product, %{
          stock: stock,
          base_stock: base,
          extra_receipts: stock - base,
          receipts_count: length(product_receipts),
          scenarios: scenarios,
          selected: selected,
          at_risk: selected.deficit > 0,
          stats: Forecast.stats(product)
        })
      end)

    current_analysis =
      Repo.one(
        from a in Analysis,
          where: a.state_key == ^state_key,
          order_by: [desc: a.requested_at, desc: a.inserted_at, desc: a.id],
          limit: 1
      )

    last_ready_analysis =
      Repo.one(
        from a in Analysis,
          as: :analysis,
          where: a.status == "ready",
          where:
            not exists(
              from n in Analysis,
                where:
                  n.id != parent_as(:analysis).id and
                    n.requested_at >= parent_as(:analysis).requested_at and
                    n.requested_at <= parent_as(:analysis).completed_at,
                select: 1
            ),
          order_by: [desc: a.requested_at, desc: a.inserted_at, desc: a.id],
          limit: 1
      )

    sold_current = products |> Enum.map(& &1.stats.current_total) |> Enum.sum()
    sold_previous = products |> Enum.map(& &1.stats.previous_total) |> Enum.sum()
    total_stock = products |> Enum.map(& &1.stock) |> Enum.sum()
    at_risk_count = products |> Enum.count(& &1.at_risk)

    %{
      demo_fingerprint: demo_fingerprint(),
      state_key: state_key,
      receipts: receipts_desc,
      stocks: stocks,
      products: products,
      totals: %{
        sold_current: sold_current,
        sold_previous: sold_previous,
        change_units: sold_current - sold_previous,
        change_pct: Format.pct(sold_previous, sold_current),
        stock: total_stock,
        at_risk_count: at_risk_count,
        products_count: length(products)
      },
      current_analysis: current_analysis,
      last_ready_analysis: last_ready_analysis,
      latest_receipt: List.first(receipts_desc),
      status: current_status(current_analysis, last_ready_analysis)
    }
  end

  def result_for(snapshot, product_id) do
    case snapshot.current_analysis do
      %Analysis{status: "ready"} = analysis ->
        case Analysis.result(analysis) do
          %{} = result -> Map.get(result, product_id)
          _ -> nil
        end

      _ ->
        nil
    end
  end

  def status_message(:preparing), do: "Готовим рекомендации."

  def status_message(:updating), do: "Обновляем рекомендации."

  def status_message(:unconfigured),
    do: "ИИ-аналитик не настроен. Расчёты доступны без рекомендаций."

  def status_message(:unavailable),
    do: "ИИ-аналитик недоступен. Расчёты доступны без рекомендаций."

  def status_message(:invalid),
    do: "Не удалось подтвердить рекомендации по данным. Показываем только расчёты."

  def status_message(_), do: "Готовим рекомендации."

  defp current_status(nil, nil), do: :preparing
  defp current_status(nil, _last_ready), do: :updating

  defp current_status(%Analysis{status: "pending", kind: "receipt"}, _last_ready),
    do: :updating

  defp current_status(%Analysis{status: "pending"}, nil), do: :preparing
  defp current_status(%Analysis{status: "pending"}, _last_ready), do: :updating

  defp current_status(%Analysis{status: "ready"}, _), do: :ready
  defp current_status(%Analysis{status: "invalid"}, _), do: :invalid
  defp current_status(%Analysis{status: "unavailable"}, _), do: :unavailable
  defp current_status(%Analysis{status: "unconfigured"}, _), do: :unconfigured
  defp current_status(_, _), do: :preparing

  defp analysis_attrs(kind, state_key, stocks, payload, receipt, now) do
    configured = Expim.Analyst.configured?()
    status = if configured, do: "pending", else: "unconfigured"

    %{
      id: Ecto.UUID.generate(),
      kind: kind,
      state_key: state_key,
      receipt_id: receipt && receipt.id,
      product_id: receipt && receipt.product_id,
      qty: receipt && receipt.qty,
      stocks_json: Jason.encode!(stocks),
      payload_json: Jason.encode!(payload),
      status: status,
      requested_at: now,
      completed_at: if(status == "unconfigured", do: now, else: nil),
      error: if(status == "unconfigured", do: "no_key", else: nil)
    }
  end

  defp scenario_payload(scenario) do
    %{
      "id" => scenario.id,
      "label" => scenario.label,
      "dec_rate" => scenario.dec_rate,
      "jan_rate" => scenario.jan_rate,
      "demand" => scenario.demand,
      "first_shortage" => scenario.first_shortage,
      "deficit" => scenario.deficit,
      "leftover" => scenario.leftover,
      "risk" => scenario.risk
    }
  end

  defp promo_payload(%{sale_day: nil}), do: nil

  defp promo_payload(product) do
    {ozon, wildberries} = product.promo_sales

    %{
      "date" => Format.short_date(Format.date_from_offset(28 + product.sale_day)),
      "description" => "Разовая акция",
      "total_units" => ozon + wildberries,
      "ozon" => ozon,
      "wildberries" => wildberries,
      "usual_daily" => %{
        "ozon" => elem(product.previous, 0),
        "wildberries" => elem(product.previous, 1)
      }
    }
  end

  defp clean_number(value) when is_float(value) do
    if value == trunc(value), do: trunc(value), else: Float.round(value, 2)
  end

  defp clean_number(value), do: value

  defp fault_mode, do: Application.get_env(:expim, :fault_mode)

  defp refresh_analysis(%Analysis{id: id} = fallback) do
    Repo.get(Analysis, id) || fallback
  end

  defp refresh_analysis(other), do: other

  defp transaction(fun) do
    try do
      case Repo.transaction(fun) do
        {:ok, value} -> {:ok, value}
        {:error, reason} -> {:error, reason}
      end
    rescue
      _error -> {:error, :storage}
    catch
      _kind, _reason -> {:error, :storage}
    end
  end
end
