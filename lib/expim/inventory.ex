defmodule Expim.Inventory do
  @moduledoc false

  import Ecto.Query

  alias Expim.{Analysis, Clock, DemoData, Forecast, Format, Receipt, Repo, Sales}

  @topic "expim:state"

  def topic, do: @topic

  def broadcast_change do
    Phoenix.PubSub.broadcast(Expim.PubSub, @topic, {:inventory_changed})
  end

  @doc "The response of a pending analysis arrived and is being validated."
  def broadcast_checking(analysis_id) do
    Phoenix.PubSub.broadcast(Expim.PubSub, @topic, {:analysis_checking, analysis_id})
  end

  def demo_fingerprint(products \\ DemoData.products()) do
    stocks = base_stocks(products)
    payload = build_payload(stocks, %{}, products)

    :crypto.hash(:sha256, :erlang.term_to_binary(payload, [:deterministic]))
    |> Base.encode16(case: :lower)
  end

  def state_key_for(receipts) do
    signature =
      receipts
      |> Enum.sort_by(& &1.id)
      |> Enum.map(fn receipt ->
        "#{receipt.id}:#{receipt.product_id}:#{receipt.qty}:#{receipt.source}"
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

  @doc "Units of each product's order that receipts have already taken."
  def from_order(receipts) do
    receipts
    |> Enum.filter(&(&1.source == "order"))
    |> Enum.group_by(& &1.product_id, & &1.qty)
    |> Map.new(fn {product_id, quantities} -> {product_id, Enum.sum(quantities)} end)
  end

  def build_payload(stocks, from_order \\ %{}, products \\ DemoData.products()) do
    payload_products =
      Enum.map(products, fn product ->
        stock = Map.fetch!(stocks, product.id)
        stats = Forecast.stats(product)
        selected = Forecast.selected(product, stock)
        scenarios = Forecast.scenarios(product, stock)
        taken = Map.get(from_order, product.id, 0)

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
            "promos" => promos_payload(product),
            "season_comparison" => product.past_season,
            "season_available" => product.season_available
          },
          "stock" => stock,
          "pricing" => %{
            "price_today" => Sales.price_on(product, Sales.today()),
            "regular_price" => product.price,
            "purchase_cost" => product.purchase_cost,
            "fees_and_delivery" => product.fees
          },
          "purchases" => %{
            "opening_stock" => product.opening,
            "opening_date" => "25.11",
            "received" => product.received,
            "received_date" => product.received_date,
            "received_order_date" => product.received_order_date,
            "sold" => stats.current_total,
            "as_of" => "23.12",
            "order_size" => product.transit,
            "received_from_order" => taken,
            "order_in_transit" => product.transit - taken,
            "received_extra" => stock - Forecast.base_stock(product) - taken,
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

  def create_receipt(product_id, qty, operation_key, source \\ "extra") do
    cond do
      not is_integer(qty) or qty <= 0 ->
        {:error, :invalid_quantity}

      is_nil(DemoData.product(product_id)) ->
        {:error, :unknown_product}

      source not in Receipt.sources() ->
        {:error, :invalid_source}

      not is_binary(operation_key) or String.trim(operation_key) == "" ->
        {:error, :invalid_operation}

      true ->
        attrs = %{product_id: product_id, qty: qty, operation_key: operation_key, source: source}

        transaction(fn ->
          case Repo.get_by(Receipt, operation_key: operation_key) do
            %Receipt{} = existing ->
              {:existing, existing, Repo.get(Analysis, existing.analysis_id)}

            nil ->
              check_order_remaining!(attrs)
              insert_new_receipt(attrs)
          end
        end)
        |> case do
          {:ok, {:created, receipt, analysis}} ->
            analysis = start_analysis(analysis)
            {:ok, %{receipt: receipt, analysis: analysis, existing: false}}

          {:ok, {:existing, receipt, analysis}} ->
            {:ok, %{receipt: receipt, analysis: analysis, existing: true}}

          {:error, {:over_order, remaining}} ->
            {:error, {:over_order, remaining}}

          {:error, _reason} ->
            {:error, :storage}
        end
    end
  end

  defp check_order_remaining!(%{source: "order", product_id: product_id, qty: qty}) do
    taken = Map.get(from_order(all_receipts()), product_id, 0)
    remaining = DemoData.product(product_id).transit - taken

    if qty > remaining, do: Repo.rollback({:over_order, remaining})
  end

  defp check_order_remaining!(_attrs), do: :ok

  defp insert_new_receipt(attrs) do
    now = Clock.now()
    analysis_id = Ecto.UUID.generate()

    changeset = Receipt.changeset(%Receipt{}, Map.put(attrs, :analysis_id, analysis_id))

    case Repo.insert(changeset) do
      {:ok, receipt} ->
        if fault_mode() == "receipt_write" do
          Repo.rollback(:storage)
        end

        analysis =
          "receipt"
          |> analysis_attrs(current_state(all_receipts()), receipt_subject(receipt), now)
          |> Map.put(:id, analysis_id)
          |> then(&Analysis.changeset(%Analysis{}, &1))
          |> Repo.insert!()

        {:created, receipt, analysis}

      {:error, %Ecto.Changeset{} = changeset} ->
        if Keyword.has_key?(changeset.errors, :operation_key) do
          case Repo.get_by(Receipt, operation_key: attrs.operation_key) do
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

  @doc """
  Repeats one failed analysis. Works only while that attempt is the latest one
  for the current stocks, so a second click or tab starts nothing.
  """
  def retry_analysis(analysis_id) do
    transaction(fn ->
      state = current_state(all_receipts())
      failed = latest_analysis(state.state_key)

      unless retryable?(failed) and failed.id == analysis_id do
        Repo.rollback(:not_retryable)
      end

      subject = %{id: failed.receipt_id, product_id: failed.product_id, qty: failed.qty}

      failed.kind
      |> analysis_attrs(state, subject, Clock.now())
      |> Map.put(:result_json, failed.result_json)
      |> then(&Analysis.changeset(%Analysis{}, &1))
      |> Repo.insert!()
    end)
    |> case do
      {:ok, analysis} -> {:ok, start_analysis(analysis)}
      {:error, :not_retryable} -> {:error, :not_retryable}
      {:error, _reason} -> {:error, :storage}
    end
  end

  def retryable?(%Analysis{status: status})
      when status in ["unavailable", "invalid", "interrupted"],
      do: Expim.Analyst.configured?()

  def retryable?(_analysis), do: false

  def restore_demo do
    transaction(fn ->
      Repo.delete_all(from a in Analysis, where: a.kind == "receipt")
      Repo.delete_all(Receipt)

      if fault_mode() == "restore_write" do
        Repo.rollback(:storage)
      end

      now = Clock.now()
      state = current_state([])
      state_key = state.state_key

      existing =
        Repo.one(
          from a in Analysis,
            where:
              a.state_key == ^state_key and a.kind == "baseline" and
                (a.status in ["pending", "ready"] or not is_nil(a.result_json)),
            order_by: [desc: a.requested_at, desc: a.inserted_at, desc: a.id],
            limit: 1
        )

      if existing do
        {:existing, existing}
      else
        analysis =
          "baseline"
          |> analysis_attrs(state, nil, now)
          |> then(&Analysis.changeset(%Analysis{}, &1))
          |> Repo.insert!()

        {:created, analysis}
      end
    end)
    |> case do
      {:ok, {:created, analysis}} ->
        {:ok, %{analysis: start_analysis(analysis), created: true}}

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
      interrupt_pending(now)

      receipts = all_receipts()
      state = current_state(receipts)
      state_key = state.state_key

      kept =
        Repo.one(
          from a in Analysis,
            where:
              a.state_key == ^state_key and
                (a.status == "ready" or not is_nil(a.result_json)),
            order_by: [desc: a.requested_at, desc: a.inserted_at, desc: a.id],
            limit: 1
        )

      if kept do
        {:existing, kept}
      else
        {kind, subject} =
          case List.last(receipts) do
            nil -> {"baseline", nil}
            latest -> {"receipt", receipt_subject(latest)}
          end

        analysis =
          kind
          |> analysis_attrs(state, subject, now)
          |> then(&Analysis.changeset(%Analysis{}, &1))
          |> Repo.insert!()

        {:created, analysis}
      end
    end)
    |> case do
      {:ok, {:created, analysis}} ->
        {:ok, %{analysis: start_analysis(analysis), created: true}}

      {:ok, {:existing, analysis}} ->
        {:ok, %{analysis: analysis, created: false}}

      {:error, _reason} ->
        {:error, :storage}
    end
  end

  defp interrupt_pending(now) do
    from(a in Analysis, where: a.status == "pending")
    |> Repo.all()
    |> Enum.each(fn analysis ->
      duration_ms = DateTime.diff(now, analysis.requested_at, :millisecond)

      analysis
      |> Ecto.Changeset.change(
        status: "interrupted",
        completed_at: now,
        error: Expim.Analyst.interrupted_error(duration_ms)
      )
      |> Repo.update!()
    end)
  end

  def snapshot do
    receipts_desc = Repo.all(from r in Receipt, order_by: [desc: r.id])
    receipts_asc = Enum.reverse(receipts_desc)
    stocks = stocks_for(receipts_asc)
    taken = from_order(receipts_asc)
    state_key = state_key_for(receipts_asc)

    products =
      Enum.map(DemoData.products(), fn product ->
        stock = Map.fetch!(stocks, product.id)
        base = Forecast.base_stock(product)
        selected = Forecast.selected(product, stock)
        from_order = Map.get(taken, product.id, 0)

        Map.merge(product, %{
          stock: stock,
          base_stock: base,
          accepted: stock - base,
          order_size: product.transit,
          from_order: from_order,
          transit: product.transit - from_order,
          selected: selected,
          at_risk: selected.deficit > 0
        })
      end)

    current_analysis = latest_analysis(state_key)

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

    %{
      demo_fingerprint: demo_fingerprint(),
      state_key: state_key,
      receipts: receipts_desc,
      stocks: stocks,
      products: products,
      totals: %{
        stock: products |> Enum.map(& &1.stock) |> Enum.sum(),
        at_risk_count: Enum.count(products, & &1.at_risk),
        products_count: length(products)
      },
      current_analysis: current_analysis,
      results: Map.take(Analysis.accepted(current_analysis), DemoData.product_ids()),
      last_ready_analysis: last_ready_analysis,
      latest_receipt: List.first(receipts_desc),
      status: current_status(current_analysis, last_ready_analysis)
    }
  end

  def result_for(snapshot, product_id), do: Map.get(snapshot.results, product_id)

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

  defp current_status(%Analysis{status: status}, _)
       when status in ["unavailable", "interrupted"],
       do: :unavailable

  defp current_status(%Analysis{status: "unconfigured"}, _), do: :unconfigured
  defp current_status(_, _), do: :preparing

  defp all_receipts, do: Repo.all(from r in Receipt, order_by: [asc: r.id])

  defp latest_analysis(state_key) do
    Repo.one(
      from a in Analysis,
        where: a.state_key == ^state_key,
        order_by: [desc: a.requested_at, desc: a.inserted_at, desc: a.id],
        limit: 1
    )
  end

  defp current_state(receipts) do
    stocks = stocks_for(receipts)

    %{
      stocks: stocks,
      state_key: state_key_for(receipts),
      payload: build_payload(stocks, from_order(receipts))
    }
  end

  defp receipt_subject(%Receipt{} = receipt),
    do: %{id: receipt.id, product_id: receipt.product_id, qty: receipt.qty}

  defp start_analysis(analysis) do
    if analysis.status == "pending", do: Expim.Analyst.enqueue(analysis.id)
    analysis = refresh_analysis(analysis)
    broadcast_change()
    analysis
  end

  defp analysis_attrs(kind, state, subject, now) do
    configured = Expim.Analyst.configured?()
    status = if configured, do: "pending", else: "unconfigured"

    %{
      id: Ecto.UUID.generate(),
      kind: kind,
      state_key: state.state_key,
      receipt_id: subject && subject.id,
      product_id: subject && subject.product_id,
      qty: subject && subject.qty,
      stocks_json: Jason.encode!(state.stocks),
      payload_json: Jason.encode!(state.payload),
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

  defp promos_payload(product) do
    Enum.map(product.promos, fn %{day: day, price: price, sales: {ozon, wildberries}} ->
      %{
        "date" => Format.short_date(Format.date_from_offset(day)),
        "price" => price,
        "total_units" => ozon + wildberries,
        "ozon" => ozon,
        "wildberries" => wildberries
      }
    end)
  end

  defp clean_number(value) when is_float(value) do
    if value == trunc(value), do: trunc(value), else: Float.round(value, 2)
  end

  defp clean_number(value), do: value

  defp fault_mode, do: Application.get_env(:expim, :fault_mode)

  defp refresh_analysis(%Analysis{id: id} = fallback) do
    Repo.get(Analysis, id) || fallback
  end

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
