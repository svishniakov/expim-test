defmodule Expim.ForecastTest do
  use ExUnit.Case, async: true

  alias Expim.{Clock, DemoData, Forecast, Format, Inventory}

  test "base stocks explain the morning 23.12 balance" do
    stocks = Inventory.base_stocks()
    assert stocks == %{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360}
  end

  test "white musk sales and marketplace totals match design" do
    product = DemoData.product("white_musk")
    stats = Forecast.stats(product)

    assert stats.current_total == 1120
    assert stats.previous_total == 896
    assert stats.current_ozon == 784
    assert stats.current_wb == 336
    assert stats.previous_ozon == 616
    assert stats.previous_wb == 280
    assert stats.change_pct == "+25%"
    assert stats.typical_total == 40
    assert stats.typical_ozon == 28
    assert stats.typical_wb == 12

    assert [ozon, wb, total] = stats.rows
    assert {ozon.previous, ozon.current} == {616, 784}
    assert {ozon.change_units, ozon.change_pct} == {168, "+27,3%"}
    assert {Format.num(ozon.avg_previous), Format.num(ozon.avg_current)} == {"22", "28"}
    assert {wb.previous, wb.current} == {280, 336}
    assert {wb.change_units, wb.change_pct} == {56, "+20%"}
    assert {Format.num(wb.avg_previous), Format.num(wb.avg_current)} == {"10", "12"}
    assert {total.previous, total.current} == {896, 1120}
    assert {total.change_units, total.change_pct} == {224, "+25%"}
    assert {Format.num(total.avg_previous), Format.num(total.avg_current)} == {"32", "40"}
    assert length(stats.daily) == 28
  end

  test "vanilla has a one-day promo and no forecast risk" do
    product = DemoData.product("black_vanilla")
    stats = Forecast.stats(product)
    selected = Forecast.selected(product, 420)

    assert stats.current_total == 640
    assert stats.previous_total == 560
    assert stats.change_pct == "+14,3%"
    assert Format.num(stats.avg_current) == "22,86"
    assert stats.typical_total == 20
    assert Enum.at(stats.daily, 27) == {60, 40}

    assert selected.demand == 300
    assert selected.deficit == 0
    assert selected.leftover == 120
    assert selected.risk == 0
    assert selected.first_shortage == nil
  end

  test "bergamot has no season history and uses typical demand" do
    product = DemoData.product("bergamot")
    stats = Forecast.stats(product)
    selected = Forecast.selected(product, 360)

    assert stats.current_total == 420
    assert stats.previous_total == 420
    assert stats.change_pct == "0%"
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

  test "day readout matches graph data" do
    white = DemoData.product("white_musk")
    reading = Forecast.readout_day(white, 27)

    assert reading.current_date == "22.12"
    assert reading.previous_date == "24.11"
    assert reading.current == %{ozon: 31, wildberries: 12, total: 43}
    assert reading.previous == %{ozon: 22, wildberries: 10, total: 32}

    day_zero = Forecast.readout_day(white, 0)
    assert day_zero.current == %{ozon: 25, wildberries: 12, total: 37}
    assert day_zero.previous == %{ozon: 22, wildberries: 10, total: 32}

    vanilla = DemoData.product("black_vanilla")
    sale = Forecast.readout_day(vanilla, 27)
    assert sale.current == %{ozon: 60, wildberries: 40, total: 100}
    assert sale.previous == %{ozon: 12, wildberries: 8, total: 20}
  end

  test "russian formatting helpers" do
    assert Format.int(178_500) == "178 500"
    assert Format.num(22.857142) == "22,86"
    assert Format.num(13.714285) == "13,71"
    assert Format.num(16.2) == "16,2"
    assert Format.pct(1876, 2180) == "+16,2%"
    assert Format.duration(3) == "3 дня"
    assert Format.duration(18) == "18 дней"
    assert Format.duration(5.5) == "5,5 дня"
    assert Format.duration(21) == "21 день"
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

    assert Enum.map(vanilla.weekly_dynamics, & &1.total) == [140, 140, 140, 220]
    assert Enum.map(vanilla.weekly_dynamics, & &1.ozon) == [84, 84, 84, 132]
    assert Enum.map(vanilla.weekly_dynamics, & &1.wildberries) == [56, 56, 56, 88]
    assert Enum.sum(Enum.map(vanilla.weekly_dynamics, & &1.total)) == 640
    assert Enum.at(vanilla.weekly_dynamics, 3).avg_daily == 220 / 7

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
