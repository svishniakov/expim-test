defmodule Expim.Sales do
  @moduledoc """
  Pure sales and money calculations by day, period and promotion.

  Days are offsets from 28.10.2026, the same scale as `Expim.DemoData`.
  """

  alias Expim.DemoData

  @periods [7, 14, 30]
  @today 56
  @last_day 55
  @sum_keys [:units, :ozon, :wildberries, :sales, :buy, :fee, :cost, :keep]

  def periods, do: @periods
  def default_period, do: 30
  def today, do: @today
  def last_day, do: @last_day

  def first_day(period), do: @today - period
  def previous_last_day(period), do: @last_day - period

  def price_on(product, day) do
    case DemoData.promo_on(product, day) do
      %{price: price} -> price
      nil -> product.price
    end
  end

  def day(product, day) do
    {ozon, wildberries} = DemoData.sales_on(product, day)
    price = price_on(product, day)
    money(day, product, price, ozon, wildberries)
  end

  def offer(product, day) do
    price = price_on(product, day)
    discount = product.price - price

    %{
      price: price,
      regular: product.price,
      discount: discount,
      percent: Float.round(discount * 100 / product.price, 1),
      earned: price - product.purchase_cost - product.fees
    }
  end

  @doc "Day rows of one product for the `period` days ending on `last`."
  def rows(product, period, last \\ @last_day) do
    Enum.map((last - period + 1)..last, fn day ->
      Map.merge(day(product, day), offer(product, day))
    end)
  end

  @doc "Totals over several products for one day."
  def combined_day(products, day) do
    products |> Enum.map(&day(&1, day)) |> total() |> Map.put(:day, day)
  end

  def combined_rows(products, period, last \\ @last_day) do
    Enum.map((last - period + 1)..last, &combined_day(products, &1))
  end

  def total(rows) do
    Map.new(@sum_keys, fn key -> {key, Enum.sum_by(rows, &Map.fetch!(&1, key))} end)
  end

  def period_total(products, period, last \\ @last_day) do
    products |> combined_rows(period, last) |> total()
  end

  @doc "Averages over the days without a discount, or `nil` when there are none."
  def regular(rows) do
    case Enum.filter(rows, &(&1.discount == 0)) do
      [] ->
        nil

      normal ->
        sum = total(normal)
        count = length(normal)

        %{
          count: count,
          units: sum.units / count,
          price: sum.sales / sum.units,
          earned: sum.keep / sum.units,
          keep: sum.keep / count,
          sales: sum.sales / count
        }
    end
  end

  def discounted(rows), do: Enum.filter(rows, &(&1.discount > 0))

  @doc "Number of promotions: consecutive days with one discounted price count once."
  def campaigns(rows) do
    rows
    |> Enum.chunk_by(& &1.price)
    |> Enum.count(fn [first | _] -> first.discount > 0 end)
  end

  @doc "The discounted day that left the most money, otherwise the last day."
  def default_day(rows) do
    case discounted(rows) do
      [] -> @last_day
      offers -> Enum.max_by(offers, &{&1.keep, &1.day}).day
    end
  end

  defp money(day, product, price, ozon, wildberries) do
    units = ozon + wildberries
    sales = units * price
    buy = units * product.purchase_cost
    fee = units * product.fees

    %{
      day: day,
      ozon: ozon,
      wildberries: wildberries,
      units: units,
      price: price,
      sales: sales,
      buy: buy,
      fee: fee,
      cost: buy + fee,
      keep: sales - buy - fee
    }
  end
end
