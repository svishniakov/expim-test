defmodule Expim.SalesTest do
  use ExUnit.Case, async: true

  alias Expim.{DemoData, Sales}

  defp products, do: DemoData.products()
  defp vanilla, do: DemoData.product("black_vanilla")

  test "30 days are the default and every period matches its previous equal period" do
    assert Sales.default_period() == 30

    expected = %{
      7 => {666, 875_840, 696_090, 179_750, 173_850},
      14 => {1_228, 1_640_720, 1_287_120, 353_600, 327_500},
      30 => {2_409, 3_250_410, 2_526_510, 723_900, 642_000}
    }

    for {period, {units, sales, cost, keep, previous}} <- expected do
      now = Sales.period_total(products(), period)
      before = Sales.period_total(products(), period, Sales.previous_last_day(period))

      assert {now.units, now.sales, now.cost, now.keep, before.keep} ==
               {units, sales, cost, keep, previous}
    end
  end

  test "30 day costs split into purchase and fees with delivery" do
    total = Sales.period_total(products(), 30)

    assert total.buy == 2_023_100
    assert total.fee == 503_410
    assert total.buy + total.fee == total.cost
  end

  test "average vanilla price follows the period while today has no discount" do
    for {period, average} <- [{7, 1163.08}, {14, 1196.98}, {30, 1226.77}] do
      total = Sales.period_total([vanilla()], period)
      assert Float.round(total.sales / total.units, 2) == average
    end

    assert Sales.offer(vanilla(), Sales.today()).price == 1_290
    assert Sales.offer(vanilla(), Sales.today()).discount == 0
  end

  test "22.12 and 21.12 are compared day by day" do
    last = Sales.combined_day(products(), 55)
    previous = Sales.combined_day(products(), 54)

    assert {last.units, last.sales, last.cost, last.keep} == {158, 186_920, 161_670, 25_250}

    assert {previous.units, previous.sales, previous.cost, previous.keep} ==
             {78, 107_720, 82_470, 25_250}
  end

  test "vanilla has five discounted days in four campaigns with the specified results" do
    rows = Sales.rows(vanilla(), 30)

    assert Enum.map(Sales.discounted(rows), &{&1.day, &1.price, &1.units, &1.keep}) == [
             {34, 1_090, 45, 4_500},
             {43, 1_190, 38, 7_600},
             {44, 1_190, 32, 6_400},
             {51, 1_140, 60, 9_000},
             {55, 1_050, 100, 6_000}
           ]

    assert Sales.campaigns(rows) == 4

    regular = Sales.regular(rows)
    assert regular.count == 25
    assert {regular.units, regular.keep, regular.price} == {20.0, 6_000.0, 1_290.0}
  end

  test "the most profitable discounted day opens first, otherwise the last day" do
    assert Sales.default_day(Sales.rows(vanilla(), 30)) == 51
    assert Sales.default_day(Sales.rows(DemoData.product("white_musk"), 30)) == 55
  end
end
