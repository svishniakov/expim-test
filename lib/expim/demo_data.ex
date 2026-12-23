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
      margin: 350,
      previous: {22, 10},
      weeks: [37, 39, 41, 43],
      typical: 40,
      season: {50, 30},
      color: "#ded5bf",
      sale_day: nil,
      promo_sales: nil,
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
      margin: 300,
      previous: {12, 8},
      weeks: nil,
      typical: 20,
      season: {20, 20},
      color: "#5a504a",
      sale_day: 27,
      promo_sales: {60, 40},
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
      margin: 280,
      previous: {10, 5},
      weeks: nil,
      typical: 15,
      season: nil,
      color: "#abbc82",
      sale_day: nil,
      promo_sales: nil,
      past_season: "Нет полной истории за прошлый сезон. Прогноз по типичному спросу",
      season_available: false
    }
  ]

  def products, do: Application.get_env(:expim, :demo_products_override) || @products

  def product(id), do: Enum.find(products(), &(&1.id == id))

  def product_ids, do: Enum.map(products(), & &1.id)

  @doc "Daily sales for the current 28-day period as [{ozon, wildberries}]."
  def daily_sales(product) do
    for day <- 0..27 do
      cond do
        product.weeks != nil ->
          week_total = Enum.at(product.weeks, div(day, 7))
          {week_total - 12, 12}

        product.sale_day == day ->
          product.promo_sales

        true ->
          product.previous
      end
    end
  end

  def previous_daily(product), do: product.previous
end
