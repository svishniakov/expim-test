defmodule ExpimWeb.SummaryLiveTest do
  use ExpimWeb.ConnCase

  alias Expim.{Analysis, Analyst, Inventory, Receipt, Repo}
  alias Expim.Test.FakeApi

  defp prepare_baseline! do
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
    FakeApi.reset()
    analysis
  end

  defp open(path \\ "/summary") do
    {:ok, view, _html} = live(authed_conn(build_conn()), path)
    view
  end

  defp text(view, selector) do
    view
    |> element(selector)
    |> render()
    |> String.replace(~r/<[^>]*>/, " ")
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  defp totals(view),
    do: Enum.map(~w(#total-sales #total-cost #total-keep), &text(view, &1))

  test "thirty days open first and every period shows the reference totals" do
    prepare_baseline!()
    view = open()

    assert has_element?(view, ~s(#period-30[aria-pressed="true"]))
    assert totals(view) == ["3 250 410 ₽", "2 526 510 ₽", "723 900 ₽"]
    assert text(view, ".totals") =~ "2 409 шт."
    assert text(view, "#total-before") =~ "642 000 ₽"

    view |> element("#period-14") |> render_click()
    assert totals(view) == ["1 640 720 ₽", "1 287 120 ₽", "353 600 ₽"]
    assert text(view, ".totals") =~ "1 228 шт."
    assert text(view, "#total-before") =~ "327 500 ₽"

    view |> element("#period-7") |> render_click()
    assert totals(view) == ["875 840 ₽", "696 090 ₽", "179 750 ₽"]
    assert text(view, ".totals") =~ "666 шт."
    assert text(view, "#total-before") =~ "173 850 ₽"
    assert FakeApi.count() == 0
  end

  test "expenses open as purchase and fees with delivery" do
    prepare_baseline!()
    view = open()

    view |> element("#breakdown") |> render_click()

    assert text(view, ~s([data-row="buy"])) =~ "2 023 100 ₽"
    assert text(view, ~s([data-row="fee"])) =~ "503 410 ₽"
    assert text(view, "#breakdown-dialog") =~ "до налогов и постоянных расходов"

    view |> element("#breakdown-dialog-close") |> render_click()
    refute has_element?(view, "dialog")
  end

  test "catalogue keeps three products with prices, results, stock and forecast" do
    prepare_baseline!()
    view = open()

    for id <- ~w(white_musk black_vanilla bergamot) do
      assert has_element?(view, "#row-" <> id)
    end

    vanilla = ~s(tr[data-item="black_vanilla"])
    assert text(view, vanilla) =~ "1 290 ₽"
    assert text(view, vanilla) =~ "1 226,77 ₽"
    assert text(view, vanilla) =~ "4 акции за 30 дней"
    assert text(view, vanilla) =~ "325 шт."
    assert text(view, vanilla) =~ "Хватит"

    view |> element("#period-14") |> render_click()
    assert text(view, vanilla) =~ "1 196,98 ₽"
    view |> element("#period-7") |> render_click()
    assert text(view, vanilla) =~ "1 163,08 ₽"

    assert text(view, "#catalogue-summary") == "На складе 805 шт. · 1 из 3 под риском"
    assert text(view, ~s(tr[data-item="white_musk"])) =~ "Не хватит 510 шт."
  end

  test "only the product with a shortage gets an action card" do
    prepare_baseline!()
    view = open()

    card = ~s(.action-card[data-item="white_musk"])
    assert text(view, card) =~ "Получить 510 шт."
    assert text(view, card) =~ "к утру 25 декабря"
    assert text(view, card) =~ "178 500 ₽"
    assert text(view, card) =~ "Уточните у поставщика раннюю поставку."
    refute has_element?(view, ~s(.action-card[data-item="black_vanilla"]))
    refute has_element?(view, ".enough")

    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "enough")
    render(view)

    refute has_element?(view, ".action-card")
    assert text(view, ".enough") =~ "До 7 января товара хватит"
    assert text(view, ".enough") =~ "720 шт."
  end

  test "the chart switches units and compares the selected day with the previous one" do
    prepare_baseline!()
    view = open()

    compare = text(view, "#compare")
    assert compare =~ "21 дек 78 шт. 107 720 ₽ 82 470 ₽ 25 250 ₽"
    assert compare =~ "22 дек 158 шт. 186 920 ₽ 161 670 ₽ 25 250 ₽"
    assert has_element?(view, ".stack-bars .kept")

    view |> element("#mode-units") |> render_click()
    assert has_element?(view, ".stack-bars .in-units")
    refute has_element?(view, ".stack-bars .kept")

    view |> element("#chart-form") |> render_change(%{"day" => "54"})
    assert text(view, "#compare") =~ "20 дек"
    assert has_element?(view, ~s(.bar-slot.chosen[data-day="2026-12-21"]))

    view |> element("#chart-form") |> render_change(%{"day" => "99"})
    assert has_element?(view, ~s(.bar-slot.chosen[data-day="2026-12-21"]))
  end

  test "the promotion explanation opens vanilla on the same date" do
    prepare_baseline!()
    view = open()

    view |> element("#open-day") |> render_click()

    assert_patch(view, "/products/black_vanilla?date=2026-12-22")
    assert text(view, ".day-nav") =~ "22 декабря"
  end

  test "cards and rows open the product and back restores the summary with focus" do
    prepare_baseline!()

    for selector <- ["#attention-white_musk", "#row-white_musk", "#row-bergamot"] do
      view = open()
      view |> element("#period-7") |> render_click()
      view |> element(selector) |> render_click()
      view |> element("#home") |> render_click()

      assert_patch(view, "/summary")
      assert has_element?(view, ~s(#period-7[aria-pressed="true"]))
      "#" <> focused = selector
      id = if focused =~ "bergamot", do: "row-bergamot", else: "row-white_musk"
      assert_push_event(view, "focus", %{id: ^id})
    end
  end

  test "browsing, periods, days and the purchase calculation send no requests" do
    prepare_baseline!()
    view = open()

    view |> element("#period-7") |> render_click()
    view |> element("#chart-form") |> render_change(%{"day" => "50"})
    view |> element("#help") |> render_click()
    view |> element("#help-ok") |> render_click()
    view |> element("#row-white_musk") |> render_click()
    view |> element("#calc") |> render_click()
    view |> element("#early-choice-2") |> render_click()
    view |> element("#calc-ok") |> render_click()
    view |> element("#settings") |> render_click()
    view |> element("#back") |> render_click()
    open("/products/black_vanilla")
    open("/settings")
    open()

    assert FakeApi.count() == 0
    assert Repo.aggregate(Analysis, :count) == 1
    assert Repo.aggregate(Receipt, :count) == 0
  end

  test "help explains the 28 day forecast and the assumed history" do
    view = open()
    view |> element("#help") |> render_click()

    help = text(view, "#help-dialog")
    assert help =~ "28 дням с 25.11 по 22.12"
    assert help =~ "за 24–27 октября приняты равными продажам 28 октября"
  end

  test "reset keeps data on cancel and failure and restores it on confirmation" do
    prepare_baseline!()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "reset", "order")
    FakeApi.reset()
    view = open("/products/white_musk")

    view |> element("#restore") |> render_click()
    assert text(view, "#reset-dialog") =~ "Восстановить демоданные?"
    refute text(view, "#reset-dialog") =~ "прототип"
    view |> element("#cancel-reset") |> render_click()
    assert Repo.aggregate(Receipt, :count) == 1

    Application.put_env(:expim, :fault_mode, "restore_write")
    view |> element("#restore") |> render_click()
    view |> element("#confirm-reset") |> render_click()

    assert text(view, "#reset-dialog") =~
             "Демоданные не изменились. Попробуйте ещё раз."

    assert Repo.aggregate(Receipt, :count) == 1

    Application.put_env(:expim, :fault_mode, nil)
    view |> element("#confirm-reset") |> render_click()

    assert_patch(view, "/summary")
    refute has_element?(view, "dialog")
    assert text(view, "#catalogue-summary") =~ "На складе 805 шт."
    assert text(view, "#journal") =~ "Пока нет новых приёмок."
    assert FakeApi.count() == 0

    snapshot = Inventory.snapshot()
    assert snapshot.status == :ready

    assert Enum.map(snapshot.products, &{&1.stock, &1.transit}) ==
             [{120, 600}, {325, 300}, {360, 225}]
  end
end
