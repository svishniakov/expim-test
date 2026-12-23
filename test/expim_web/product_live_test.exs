defmodule ExpimWeb.ProductLiveTest do
  use ExpimWeb.ConnCase

  alias Expim.{Analysis, Analyst, Inventory, Receipt, Repo}
  alias Expim.Test.FakeApi

  defp prepare_baseline! do
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
    FakeApi.reset()
    analysis
  end

  defp delayed!(delay_ms) do
    Application.put_env(:expim, :analyst_sync, false)
    Application.put_env(:expim, :api_timeout_ms, 5_000)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => delay_ms})
  end

  defp open(path \\ "/products/white_musk") do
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

  defp submit(view, qty, kind) do
    view |> element("#receive") |> render_click()

    view
    |> form("#receipt", %{"qty" => qty, "kind" => kind})
    |> render_submit()
  end

  test "analyst conclusions open the page above the calculations" do
    prepare_baseline!()
    {:ok, view, html} = live(authed_conn(build_conn()), "/products/white_musk")

    {card, _} = :binary.match(html, ~s(id="analyst-card"))
    {history, _} = :binary.match(html, "price-history")
    assert card < history

    analyst = text(view, "#analyst-card")
    assert analyst =~ "Есть риск дефицита"
    assert analyst =~ "Узнайте у поставщика, можно ли получить недостающее из заказа раньше."
    assert analyst =~ "Расчёт приложения Запросить раньше: 510 шт. из 600 шт. в пути"
    assert analyst =~ ~r/Обновлено \d{2}\.\d{2}\.\d{4} в \d{2}:\d{2} МСК/
    assert text(view, ".purchase") =~ "Товар может закончиться 25 декабря"
    assert text(view, ".purchase") =~ "178 500 ₽"
    assert text(view, ".head-cost") =~ "1 490 ₽"

    vanilla = open("/products/black_vanilla")
    assert text(vanilla, ".purchase") =~ "Запаса достаточно"
    assert text(vanilla, ".purchase") =~ "К 7 января останется 25 шт."
    refute has_element?(vanilla, "#calc")
  end

  test "vanilla opens on 18.12 and compares each day with a usual one" do
    prepare_baseline!()
    view = open("/products/black_vanilla")

    assert text(view, ".day-nav") =~ "18 декабря"
    day = text(view, "#read-day")
    assert day =~ "Осталось за день 9 000 ₽ На 3 000 ₽ больше, чем обычно"
    assert day =~ "Продано 20 шт. 60 шт."

    view |> element("#pick-2026-12-22") |> render_click()
    day = text(view, "#read-day")
    assert day =~ "Осталось за день 6 000 ₽ Столько же, сколько обычно"
    assert day =~ "100 шт."

    for date <- ~w(2026-12-01 2026-12-10 2026-12-11 2026-12-18 2026-12-22) do
      assert has_element?(view, "#pick-" <> date)
    end

    assert text(view, ".history-footer") =~ "за 25 дней без скидок"
  end

  test "the day follows the graph input and arrows and stays inside the period" do
    prepare_baseline!()
    view = open("/products/black_vanilla")
    view |> element("#period-7") |> render_click()

    assert text(view, ".day-nav") =~ "18 декабря"
    view |> element("#track-form") |> render_change(%{"day" => "49"})
    assert text(view, ".day-nav") =~ "16 декабря"
    assert text(view, ".chosen-label") == "16 дек"
    assert has_element?(view, "#day-previous[disabled]")

    view |> element("#track-form") |> render_change(%{"day" => "48"})
    assert text(view, ".day-nav") =~ "16 декабря"

    view |> element("#day-next") |> render_click()
    assert text(view, ".day-nav") =~ "17 декабря"

    view |> element("#track-form") |> render_change(%{"day" => "55"})
    assert has_element?(view, "#day-next[disabled]")
    assert text(view, ".chosen-label") == "22 дек"
    assert text(view, "#read-day") =~ "100 шт."
    assert has_element?(view, ~s(#track-input-7[min="49"][max="55"][value="55"]))
  end

  test "a date in the address opens that day and a foreign one is ignored" do
    prepare_baseline!()

    assert text(open("/products/black_vanilla?date=2026-12-10"), ".day-nav") =~ "10 декабря"
    assert text(open("/products/black_vanilla?date=2027-01-05"), ".day-nav") =~ "18 декабря"
    assert text(open("/products/black_vanilla?date=abc"), ".day-nav") =~ "18 декабря"
  end

  test "the sales period does not change stock, forecast or purchase calculation" do
    prepare_baseline!()
    view = open()

    stock = fn ->
      {text(view, ".purchase"), text(view, "#basis-white_musk"), text(view, "#orders-white_musk")}
    end

    before = stock.()

    for period <- [7, 14, 30] do
      view |> element("#period-#{period}") |> render_click()
      assert stock.() == before
    end
  end

  test "the purchase calculation subtracts timely units and changes nothing" do
    prepare_baseline!()
    view = open()
    view |> element("#calc") |> render_click()

    for {early, missing, cost} <- [
          {"0", "510 шт.", "459 000 ₽"},
          {"255", "255 шт.", "229 500 ₽"},
          {"510", "0 шт.", "0 ₽"}
        ] do
      view |> element("#calc-form") |> render_change(%{"early" => early})
      budget = text(view, "#budget")
      assert budget =~ "Докупить отдельно #{missing}"
      assert budget =~ cost
    end

    assert text(view, "#budget") =~ "На 7 января останется получить 90 шт."

    for invalid <- ["1,5", "-1", "601", ""] do
      view |> element("#calc-form") |> render_change(%{"early" => invalid})
      assert text(view, "#budget") == "Введите целое число от 0 до 600."
    end

    assert Repo.aggregate(Receipt, :count) == 0
    assert FakeApi.count() == 0
  end

  for {qty, kind, stock, transit, outcome, label} <- [
        {"100", "extra", "220 шт.", 600, "До 7 января не хватит 410 шт.",
         "Дополнительная партия"},
        {"100", "order", "220 шт.", 500, "До 7 января не хватит 410 шт.", "Из январского заказа"},
        {"600", "extra", "720 шт.", 600, "останется 90 шт.", "Дополнительная партия"},
        {"600", "order", "720 шт.", 0, "останется 90 шт.", "Из январского заказа"}
      ] do
    test "receipt of #{qty} (#{kind}) updates stock at once and keeps sales" do
      prepare_baseline!()
      view = open()
      sales = text(view, ".totals")

      submit(view, unquote(qty), unquote(kind))

      refute has_element?(view, "#receive-dialog")
      assert_push_event(view, "focus", %{id: "analyst-card"})
      banner = text(view, "#receipt-banner")
      assert banner =~ "На складе 120 → #{unquote(stock)}"
      assert banner =~ unquote(outcome)
      assert text(view, "#journal-white_musk") =~ unquote(label)
      assert text(view, ".totals") == sales

      white = Enum.find(Inventory.snapshot().products, &(&1.id == "white_musk"))
      assert white.transit == unquote(transit)
    end
  end

  test "invalid quantities are explained, kept in the form and send nothing" do
    prepare_baseline!()
    view = open()
    view |> element("#receive") |> render_click()

    for value <- ["", "abc", "0", "1,5", "-5", "2.5"] do
      view |> form("#receipt", %{"qty" => value}) |> render_submit()

      assert text(view, "#receipt-error") == "Введите целое число штук больше нуля."
      assert has_element?(view, ~s(#qty[value="#{value}"]))
    end

    view |> form("#receipt", %{"qty" => "601", "kind" => "order"}) |> render_submit()

    assert text(view, "#receipt-error") ==
             "Из этого заказа можно принять ещё не больше 600 шт."

    assert has_element?(view, ~s(#qty[value="601"]))
    assert has_element?(view, "#kind-order[checked]")
    assert Repo.aggregate(Receipt, :count) == 0
    assert FakeApi.count() == 0
  end

  test "a second tab cannot take the same batch and sees the new remainder" do
    prepare_baseline!()
    first = open()
    second = open()

    second |> element("#receive") |> render_click()
    second |> form("#receipt", %{"qty" => "600", "kind" => "order"}) |> render_change()

    submit(first, "600", "order")
    second |> form("#receipt") |> render_submit()

    assert text(second, "#receipt-error") ==
             "Из этого заказа можно принять ещё не больше 0 шт."

    assert text(second, "#receive-dialog") =~ "Весь заказ на 7 января уже принят."
    assert has_element?(second, ~s(#qty[value="600"]))
    assert Repo.aggregate(Receipt, :count) == 1
    assert FakeApi.count() == 1
  end

  test "a storage failure keeps the form and the same submission can be repeated" do
    prepare_baseline!()
    view = open()
    Application.put_env(:expim, :fault_mode, "receipt_write")

    submit(view, "600", "extra")

    assert text(view, "#receipt-error") == "Приёмка не сохранена. Попробуйте ещё раз."
    assert has_element?(view, ~s(#qty[value="600"]))
    assert Repo.aggregate(Receipt, :count) == 0

    Application.put_env(:expim, :fault_mode, nil)
    key = operation_key(render(view))
    view |> form("#receipt") |> render_submit()
    render_submit(view, "receipt_submit", %{"qty" => "600", "operation_key" => key})

    assert Repo.aggregate(Receipt, :count) == 1
    assert FakeApi.count() == 1
  end

  test "waiting, checking and the ready answer replace each other without reload" do
    prepare_baseline!()
    delayed!(600)
    view = open()

    submit(view, "100", "extra")

    card = text(view, "#analyst-card")
    assert card =~ "Приёмка записана"
    assert card =~ "На складе 120 → 220 шт."
    assert card =~ "не хватит 410 шт."
    assert card =~ "143 500 ₽"
    assert card =~ "ИИ-аналитик сопоставляет запас со спросом"
    assert has_element?(view, "#analyst-card .analyst-spin")
    refute card =~ "Есть риск дефицита"
    assert FakeApi.completed() == 0

    reloaded = open()
    assert has_element?(reloaded, ~s(#analyst-card[data-state="waiting"]))

    %{current_analysis: %{id: id}} = Inventory.snapshot()
    send(view.pid, {:analysis_checking, id})
    assert text(view, "#analyst-card") =~ "Проверяем ответ по данным"
    assert has_element?(view, ~s(#settings[data-state="checking"]))

    wait_until(fn -> Repo.get(Analysis, id).status == "ready" end)

    card = wait_render(view, "Есть риск дефицита") && text(view, "#analyst-card")
    assert card =~ "410 шт. из 600 шт. в пути, к утру 27 декабря"
    assert card =~ ~r/Обновлено \d{2}\.\d{2}\.\d{4} в \d{2}:\d{2} МСК/
    assert has_element?(view, ~s(#analyst-card[data-state="ready"]))
  end

  test "a new receipt hides earlier advice on every screen of every tab" do
    prepare_baseline!()
    delayed!(1_500)

    product = open()
    summary = open("/summary")
    vanilla = open("/products/black_vanilla")
    bergamot = open("/products/bergamot")
    settings = open("/settings")

    assert text(vanilla, "#analyst-card") =~ "Риска дефицита нет"

    submit(product, "100", "extra")

    for view <- [vanilla, bergamot] do
      assert has_element?(view, ~s(#analyst-card[data-state="waiting"]))
      refute text(view, "#analyst-card") =~ "Риска дефицита нет"
      assert text(view, "#analyst-card") =~ "после приёмки «Белый мускус»"
    end

    assert has_element?(summary, ~s(.action-card .smart[data-state="waiting"]))
    refute text(summary, ".action-card .smart") =~ "510"
    assert has_element?(settings, ~s(#progress[data-state="waiting"]))

    for view <- [product, summary, vanilla, bergamot, settings] do
      assert has_element?(view, ~s(#settings[data-state="waiting"]))
    end

    wait_until(fn -> Inventory.snapshot().status == :ready end, 5_000)

    for view <- [product, vanilla, bergamot] do
      assert has_element?(view, ~s(#analyst-card[data-state="ready"]))
    end

    assert has_element?(summary, ~s(.action-card .smart[data-state="ready"]))
    assert has_element?(settings, ~s(#progress[data-state="ready"]))
  end

  for {mode, reason} <- [
        {"error", "ИИ-аналитик недоступен."},
        {"bad_number", "Не удалось подтвердить рекомендации по данным."}
      ] do
    test "a failed analysis (#{mode}) explains itself and is retried once from two tabs" do
      Application.put_env(:expim, :analyst_sync, true)

      FakeApi.set_mode(%{
        "mode" => unquote(mode),
        "product" => "white_musk,black_vanilla,bergamot"
      })

      assert {:ok, _} = Analyst.bootstrap()

      first = open()
      second = open()

      card = text(first, "#analyst-card")
      assert card =~ "Не удалось обновить выводы"
      assert card =~ unquote(reason)
      assert text(first, ".purchase") =~ "178 500 ₽"
      assert has_element?(first, "#retry-analysis")

      FakeApi.reset()
      delayed!(400)
      %{current_analysis: %{id: failed}} = Inventory.snapshot()

      first |> element("#retry-analysis") |> render_click()
      render_click(first, "retry", %{"id" => failed})
      render_click(second, "retry", %{"id" => failed})

      refute has_element?(first, "#retry-analysis")
      refute has_element?(second, "#retry-analysis")

      wait_until(fn -> Inventory.snapshot().status == :ready end)
      assert FakeApi.count() == 1
      assert Repo.aggregate(Receipt, :count) == 0
      refute has_element?(first, "#retry-analysis")
    end
  end

  test "an unconfigured analyst offers no retry" do
    Application.put_env(:expim, :api_key, nil)
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, _} = Analyst.bootstrap()
    view = open()

    assert text(view, "#analyst-card") =~ "ИИ-аналитик не настроен."
    refute has_element?(view, "#retry-analysis")
    assert has_element?(view, "#accept")
  end

  test "another tab's receipt keeps period, day, form values and the open dialog" do
    prepare_baseline!()
    view = open("/products/black_vanilla")
    view |> element("#period-14") |> render_click()
    view |> element("#pick-2026-12-11") |> render_click()
    view |> element("#receive") |> render_click()
    view |> form("#receipt", %{"qty" => "40", "kind" => "order"}) |> render_change()

    assert {:ok, _} = Inventory.create_receipt("white_musk", 100, "other-tab")

    assert has_element?(view, ~s(#period-14[aria-pressed="true"]))
    assert text(view, ".day-nav") =~ "11 декабря"
    assert has_element?(view, "#receive-dialog")
    assert has_element?(view, ~s(#qty[value="40"]))
    assert has_element?(view, "#kind-order[checked]")
  end

  test "settings return keeps the chosen day of the product" do
    prepare_baseline!()
    view = open("/products/black_vanilla")
    view |> element("#pick-2026-12-10") |> render_click()

    view |> element("#settings") |> render_click()
    view |> element("#back") |> render_click()

    assert_patch(view, "/products/black_vanilla")
    assert text(view, ".day-nav") =~ "10 декабря"
  end

  test "an unknown product leads to the summary" do
    assert {:error, {:live_redirect, %{to: "/summary"}}} =
             live(authed_conn(build_conn()), "/products/unknown")
  end
end
