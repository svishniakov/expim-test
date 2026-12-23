defmodule Expim.ForecastTest do
  use ExUnit.Case, async: true

  alias Expim.{Clock, DemoData, Forecast, Format, Inventory}

  test "base stocks explain the morning 23.12 balance" do
    stocks = Inventory.base_stocks()
    assert stocks == %{"white_musk" => 120, "black_vanilla" => 325, "bergamot" => 360}
  end

  test "white musk sales and marketplace totals match design" do
    stats = Forecast.stats(DemoData.product("white_musk"))

    assert stats.current_total == 1120
    assert stats.previous_total == 896
    assert stats.current_ozon == 784
    assert stats.current_wb == 336
    assert stats.previous_ozon == 616
    assert stats.previous_wb == 280
    assert stats.typical_total == 40
    assert stats.typical_ozon == 28
    assert stats.typical_wb == 12
  end

  test "vanilla keeps the forecast on the usual day despite promotions" do
    product = DemoData.product("black_vanilla")
    stats = Forecast.stats(product)
    selected = Forecast.selected(product, 325)

    assert stats.current_total == 735
    assert stats.previous_total == 560
    assert stats.typical_total == 20
    assert List.last(DemoData.daily_sales(product)) == {60, 40}

    assert selected.demand == 300
    assert selected.deficit == 0
    assert selected.leftover == 25
    assert selected.risk == 0
    assert selected.first_shortage == nil
  end

  test "bergamot has no season history and uses typical demand" do
    product = DemoData.product("bergamot")
    stats = Forecast.stats(product)
    selected = Forecast.selected(product, 360)

    assert stats.current_total == 420
    assert stats.previous_total == 420
    assert stats.typical_total == 15
    assert selected.label == "Типичный спрос"
    assert selected.demand == 225
    assert selected.deficit == 0
    assert selected.leftover == 135
    assert selected.risk == 0
  end

  test "white musk scenarios match AC-04" do
    product = DemoData.product("white_musk")
    [typical, holiday] = Forecast.scenarios(product, 120)

    assert typical.label == "Типичный спрос"
    assert {typical.dec_rate, typical.jan_rate, typical.demand} == {40, 40, 600}
    assert {typical.first_shortage, typical.deficit, typical.risk} == {"26.12", 480, 168_000}

    assert holiday.label == "С учётом праздников"
    assert {holiday.dec_rate, holiday.jan_rate, holiday.demand} == {50, 30, 630}
    assert {holiday.first_shortage, holiday.deficit, holiday.risk} == {"25.12", 510, 178_500}

    assert Forecast.selected(product, 120).id == "holiday"
  end

  test "boundary receipts give AC-11 forecast values" do
    product = DemoData.product("white_musk")

    at_240 = Forecast.selected(product, 120 + 240)
    assert {at_240.deficit, at_240.risk, at_240.first_shortage} == {270, 94_500, "30.12"}

    at_480 = Forecast.selected(product, 120 + 480)
    assert {at_480.deficit, at_480.risk, at_480.first_shortage} == {30, 10_500, "06.01"}

    at_510 = Forecast.selected(product, 120 + 510)
    assert {at_510.deficit, at_510.risk, at_510.leftover, at_510.first_shortage} == {0, 0, 0, nil}
  end

  test "receipt 100 leaves deficit 410 and risk 143 500" do
    selected = Forecast.selected(DemoData.product("white_musk"), 220)
    assert {selected.deficit, selected.risk, selected.first_shortage} == {410, 143_500, "27.12"}
  end

  test "shortage morning shows stock and demand of the first short day" do
    product = DemoData.product("white_musk")
    selected = Forecast.selected(product, 120)

    assert Forecast.shortage_morning(selected, 120) == %{stock: 20, demand: 50}
    assert Forecast.shortage_morning(Forecast.selected(product, 630), 630) == nil
  end

  test "purchase plan counts only the units the order does not bring in time" do
    plan = &Forecast.purchase_plan(510, 600, 900, &1)

    assert plan.("0") == {:ok, %{early: 0, missing: 510, cost: 459_000, left: 600}}
    assert plan.("255") == {:ok, %{early: 255, missing: 255, cost: 229_500, left: 345}}
    assert plan.(" 510 ") == {:ok, %{early: 510, missing: 0, cost: 0, left: 90}}
    assert plan.("600") == {:ok, %{early: 600, missing: 0, cost: 0, left: 0}}

    for invalid <- ["", "1,5", "1.5", "-1", "601", "abc", "10 шт."] do
      assert plan.(invalid) == :error, "expected an error for #{inspect(invalid)}"
    end
  end

  test "russian formatting helpers" do
    assert Format.int(178_500) == "178 500"
    assert Format.num(22.857142) == "22,86"
    assert Format.num(16.2) == "16,2"
    assert Format.pct(1876, 2180) == "+16,2%"
    assert Format.rub(1163.0769) == "1\u00a0163,08\u00a0₽"
    assert Format.qty(1228) == "1\u00a0228\u00a0шт."
    assert Format.day_month(55) == "22 декабря"
    assert Format.day_month_short(55) == "22 дек"
    assert Format.day_range(26, 55) == "23 ноября – 22 декабря"

    assert Enum.map([1, 2, 5, 11, 21], &Format.plural(&1, "акция", "акции", "акций")) ==
             ["акция", "акции", "акций", "акций", "акция"]
  end

  test "stats include previous typical day and weekly dynamics for every product" do
    white = Forecast.stats(DemoData.product("white_musk"))
    vanilla = Forecast.stats(DemoData.product("black_vanilla"))
    bergamot = Forecast.stats(DemoData.product("bergamot"))

    assert {white.previous_typical_ozon, white.previous_typical_wb, white.previous_typical_total} ==
             {22, 10, 32}

    assert {white.typical_ozon, white.typical_wb, white.typical_total} == {28, 12, 40}

    assert Enum.map(white.weekly_dynamics, & &1.total) == [259, 273, 287, 301]
    assert Enum.map(white.weekly_dynamics, & &1.avg_daily) == [37.0, 39.0, 41.0, 43.0]
    assert Enum.map(white.weekly_dynamics, & &1.ozon) == [175, 189, 203, 217]
    assert Enum.map(white.weekly_dynamics, & &1.wildberries) == [84, 84, 84, 84]
    assert Enum.sum(Enum.map(white.weekly_dynamics, & &1.total)) == 1120

    assert Enum.map(vanilla.weekly_dynamics, & &1.total) == [165, 140, 170, 260]
    assert Enum.map(vanilla.weekly_dynamics, & &1.ozon) == [99, 84, 102, 156]
    assert Enum.map(vanilla.weekly_dynamics, & &1.wildberries) == [66, 56, 68, 104]
    assert Enum.sum(Enum.map(vanilla.weekly_dynamics, & &1.total)) == 735
    assert Enum.at(vanilla.weekly_dynamics, 3).avg_daily == 260 / 7

    assert Enum.map(bergamot.weekly_dynamics, & &1.total) == [105, 105, 105, 105]
    assert Enum.map(bergamot.weekly_dynamics, & &1.avg_daily) == [15.0, 15.0, 15.0, 15.0]
    assert Enum.sum(Enum.map(bergamot.weekly_dynamics, & &1.total)) == 420
  end

  test "journal time uses Moscow time and changes day at midnight MSK" do
    assert Clock.format_journal(~U[2026-12-23 21:30:00Z]) == "24.12.2026, 00:30"
    assert Clock.format_datetime(~U[2026-12-23 21:30:00Z]) == "24.12.2026 в 00:30"
    assert Clock.format_journal(~U[2026-12-23 20:59:00Z]) == "23.12.2026, 23:59"
  end
end
