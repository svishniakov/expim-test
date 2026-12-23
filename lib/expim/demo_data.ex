defmodule Expim.DemoData do
  @moduledoc false

  @products [
    %{
      id: "white_musk",
      name: "Белый мускус",
      opening: 240,
      received: 1000,
      received_date: "28.11",
      received_order_date: "18.11",
      transit_order_date: "15.12",
      transit: 600,
      price: 1_490,
      purchase_cost: 900,
      fees: 240,
      margin: 350,
      previous: {22, 10},
      weeks: [37, 39, 41, 43],
      typical: 40,
      season: {50, 30},
      color: "#ded5bf",
      promos: [],
      past_season:
        "С 25.11 по 22.12.2025 типичный спрос был 32 шт. в день. С 23 по 31 декабря он вырос до 40 (+25%), а с 1 по 6 января 2026 года упал до 24 (−25%).",
      season_available: true
    },
    %{
      id: "black_vanilla",
      name: "Чёрная ваниль",
      opening: 460,
      received: 600,
      received_date: "28.11",
      received_order_date: "18.11",
      transit_order_date: "15.12",
      transit: 300,
      price: 1_290,
      purchase_cost: 800,
      fees: 190,
      margin: 300,
      previous: {12, 8},
      weeks: nil,
      typical: 20,
      season: {20, 20},
      color: "#5a504a",
      promos: [
        %{day: 34, price: 1_090, sales: {27, 18}},
        %{day: 43, price: 1_190, sales: {23, 15}},
        %{day: 44, price: 1_190, sales: {19, 13}},
        %{day: 51, price: 1_140, sales: {36, 24}},
        %{day: 55, price: 1_050, sales: {60, 40}}
      ],
      past_season:
        "Год назад до и после Нового года спрос оставался на уровне базы, 20 шт. в день.",
      season_available: true
    },
    %{
      id: "bergamot",
      name: "Бергамот",
      opening: 480,
      received: 300,
      received_date: "28.11",
      received_order_date: "18.11",
      transit_order_date: "15.12",
      transit: 225,
      price: 1_190,
      purchase_cost: 750,
      fees: 160,
      margin: 280,
      previous: {10, 5},
      weeks: nil,
      typical: 15,
      season: nil,
      color: "#abbc82",
      promos: [],
      past_season: "Нет полной истории за прошлый сезон. Прогноз по типичному спросу",
      season_available: false
    }
  ]

  def products, do: Application.get_env(:expim, :demo_products_override) || @products

  def product(id), do: Enum.find(products(), &(&1.id == id))

  def product_ids, do: Enum.map(products(), & &1.id)

  @current_start 28
  @history_start -4
  @last_day 55

  @doc """
  Day offsets count from 28.10.2026. History starts on 24.10, the current
  28 days start on 25.11 and end on 22.12.
  """
  def day_range, do: @history_start..@last_day

  @doc "Sales of one day as {ozon, wildberries}."
  def sales_on(product, day) when day < @current_start and day >= @history_start,
    do: product.previous

  def sales_on(product, day) when day in @current_start..@last_day do
    case promo_on(product, day) do
      %{sales: sales} ->
        sales

      nil ->
        if product.weeks do
          week_total = Enum.at(product.weeks, div(day - @current_start, 7))
          {week_total - 12, 12}
        else
          product.previous
        end
    end
  end

  def promo_on(product, day), do: Enum.find(product.promos, &(&1.day == day))

  @doc "Daily sales for the current 28-day period as [{ozon, wildberries}]."
  def daily_sales(product) do
    Enum.map(@current_start..@last_day, &sales_on(product, &1))
  end

  def previous_daily(product), do: product.previous
end
