defmodule Expim.Forecast do
  @moduledoc false

  alias Expim.{DemoData, Format}

  @doc """
  Pure forecast calculation. Returns demand, deficit, leftover, first shortage
  date and margin income at risk.
  """
  def compute(stock, dec_rate, jan_rate, margin) do
    demand = dec_rate * 9 + jan_rate * 6
    deficit = max(0, demand - stock)
    leftover = max(0, stock - demand)
    risk = deficit * margin

    full_days =
      if stock < dec_rate * 9 do
        div(stock, dec_rate)
      else
        9 + div(stock - dec_rate * 9, jan_rate)
      end

    first_shortage =
      if deficit > 0 do
        Format.short_date(Format.date_from_offset(56 + full_days))
      else
        nil
      end

    %{
      dec_rate: dec_rate,
      jan_rate: jan_rate,
      demand: demand,
      deficit: deficit,
      leftover: leftover,
      risk: risk,
      first_shortage: first_shortage,
      full_days: full_days
    }
  end

  @doc "Forecast scenarios shown on product page and sent to the analyst."
  def scenarios(product, stock) do
    cond do
      product.weeks != nil ->
        normal = compute(stock, product.typical, product.typical, product.margin)
        holiday = compute(stock, elem(product.season, 0), elem(product.season, 1), product.margin)

        [
          Map.merge(normal, %{id: "typical", label: "Типичный спрос"}),
          Map.merge(holiday, %{id: "holiday", label: "С учётом праздников"})
        ]

      product.season != nil ->
        seasonal =
          compute(stock, elem(product.season, 0), elem(product.season, 1), product.margin)

        [
          Map.merge(seasonal, %{
            id: "season",
            label: "Типичный спрос и прогноз с учётом праздников"
          })
        ]

      true ->
        typical = compute(stock, product.typical, product.typical, product.margin)
        [Map.merge(typical, %{id: "typical", label: "Типичный спрос"})]
    end
  end

  @doc "Forecast scenario used to assess risk for this product."
  def selected(product, stock) do
    product
    |> scenarios(stock)
    |> Enum.find(fn scenario -> scenario.id in ["holiday", "season"] end) ||
      List.first(scenarios(product, stock))
  end

  def base_stock(product) do
    product.opening + product.received - stats(product).current_total
  end

  @doc "Sales aggregates for the two 28-day periods."
  def stats(product) do
    daily = DemoData.daily_sales(product)
    previous_daily = DemoData.previous_daily(product)

    current_ozon_values = Enum.map(daily, &elem(&1, 0))
    current_wb_values = Enum.map(daily, &elem(&1, 1))
    current_total_values = Enum.map(daily, &(&1 |> Tuple.to_list() |> Enum.sum()))

    current_ozon = Enum.sum(current_ozon_values)
    current_wb = Enum.sum(current_wb_values)
    current_total = current_ozon + current_wb

    previous_ozon_daily = elem(previous_daily, 0)
    previous_wb_daily = elem(previous_daily, 1)
    previous_total_daily = previous_ozon_daily + previous_wb_daily
    previous_ozon = previous_ozon_daily * 28
    previous_wb = previous_wb_daily * 28
    previous_total = previous_ozon + previous_wb

    ozon_median = median(current_ozon_values)
    wb_median = median(current_wb_values)
    total_median = median(current_total_values)

    previous_ozon_median = median(List.duplicate(previous_ozon_daily, 28))
    previous_wb_median = median(List.duplicate(previous_wb_daily, 28))
    previous_total_median = median(List.duplicate(previous_total_daily, 28))

    weekly_dynamics =
      daily
      |> Enum.chunk_every(7)
      |> Enum.with_index()
      |> Enum.map(fn {week_days, index} ->
        week_ozon = week_days |> Enum.map(&elem(&1, 0)) |> Enum.sum()
        week_wb = week_days |> Enum.map(&elem(&1, 1)) |> Enum.sum()
        week_total = week_ozon + week_wb
        start_offset = 28 + index * 7

        %{
          week: index + 1,
          from: Format.short_date(Format.date_from_offset(start_offset)),
          to: Format.short_date(Format.date_from_offset(start_offset + 6)),
          total: week_total,
          avg_daily: week_total / 7,
          ozon: week_ozon,
          wildberries: week_wb
        }
      end)

    rows = [
      %{
        name: "Ozon",
        previous: previous_ozon,
        current: current_ozon,
        change_units: current_ozon - previous_ozon,
        change_pct: Format.pct(previous_ozon, current_ozon),
        avg_previous: previous_ozon_daily,
        avg_current: current_ozon / 28,
        typical: ozon_median
      },
      %{
        name: "Wildberries",
        previous: previous_wb,
        current: current_wb,
        change_units: current_wb - previous_wb,
        change_pct: Format.pct(previous_wb, current_wb),
        avg_previous: previous_wb_daily,
        avg_current: current_wb / 28,
        typical: wb_median
      },
      %{
        name: "Всего",
        previous: previous_total,
        current: current_total,
        change_units: current_total - previous_total,
        change_pct: Format.pct(previous_total, current_total),
        avg_previous: previous_total_daily,
        avg_current: current_total / 28,
        typical: total_median
      }
    ]

    %{
      daily: daily,
      previous_daily: previous_daily,
      current_ozon: current_ozon,
      current_wb: current_wb,
      current_total: current_total,
      previous_ozon: previous_ozon,
      previous_wb: previous_wb,
      previous_total: previous_total,
      change_units: current_total - previous_total,
      change_pct: Format.pct(previous_total, current_total),
      avg_current: current_total / 28,
      avg_previous: previous_total_daily,
      typical_ozon: ozon_median,
      typical_wb: wb_median,
      typical_total: total_median,
      previous_typical_ozon: previous_ozon_median,
      previous_typical_wb: previous_wb_median,
      previous_typical_total: previous_total_median,
      weekly_dynamics: weekly_dynamics,
      rows: rows
    }
  end

  def readout_day(product, day) when is_integer(day) and day in 0..27 do
    daily = DemoData.daily_sales(product)
    current = Enum.at(daily, day)
    previous = DemoData.previous_daily(product)

    %{
      current_date: Format.short_date(Format.date_from_offset(28 + day)),
      previous_date: Format.short_date(Format.date_from_offset(day)),
      current: %{
        ozon: elem(current, 0),
        wildberries: elem(current, 1),
        total: elem(current, 0) + elem(current, 1)
      },
      previous: %{
        ozon: elem(previous, 0),
        wildberries: elem(previous, 1),
        total: elem(previous, 0) + elem(previous, 1)
      }
    }
  end

  defp median(values) do
    sorted = Enum.sort(values)
    n = length(sorted)

    if rem(n, 2) == 1 do
      Enum.at(sorted, div(n, 2))
    else
      (Enum.at(sorted, div(n, 2) - 1) + Enum.at(sorted, div(n, 2))) / 2
    end
  end
end
