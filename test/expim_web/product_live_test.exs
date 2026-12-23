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

  defp qty_input_value(html) do
    tag = Regex.run(~r/<input[^>]*id="qty"[^>]*>/, html) |> List.first()

    case Regex.run(~r/value="([^"]*)"/, tag || "") do
      [_, value] -> value
      _ -> nil
    end
  end

  test "white musk page shows verdict, two scenarios, purchases, graph and 28 day pairs", %{
    conn: conn
  } do
    prepare_baseline!()
    {:ok, _view, html} = live(authed_conn(conn), "/products/white_musk")

    assert html =~ "К сводке"
    assert html =~ "Белый мускус"
    assert html =~ "Есть риск дефицита"
    assert html =~ "Основание"
    assert html =~ "Действие"
    assert html =~ "Что может измениться"
    assert html =~ "Продажи растут. На складе 120 шт. при ожидаемом спросе 630 шт."
    assert html =~ "Уточнить у поставщика, можно ли получить 510 шт. до начала продаж 25.12."
    assert html =~ "Пока перенос не подтверждён."
    assert html =~ "оставшиеся 90 шт."

    assert html =~ "Прогноз до 07.01"
    assert html =~ "Типичный спрос"
    assert html =~ "40 шт./день"
    assert html =~ "600 шт."
    assert html =~ "Дефицит 480 шт. · 26.12"
    assert html =~ "168 000 ₽"
    assert html =~ "С учётом праздников"
    assert html =~ "50 шт./день"
    assert html =~ "30 шт./день"
    assert html =~ "630 шт."
    assert html =~ "510 шт. до начала продаж 25.12"
    assert html =~ ~s(<span class="warn">)
    assert html =~ "178 500 ₽"
    assert html =~ "Столько можно недополучить, если прогноз сбудется. Убыток ещё не возник."
    assert html =~ "На утро 25.12 после двух дней по 50 шт. останется 20 шт. из нужных 50."
    assert html =~ "С 25.11 по 22.12.2025 типичный спрос был 32 шт. в день."

    assert html =~ "Закупки и поступления"
    assert html =~ "На утро 25.11"
    assert html =~ "240 шт."
    assert html =~ "Заказ от 18.11 · Принято 28.11"
    assert html =~ "+1 000 шт."
    assert html =~ "Продано по 22.12"
    assert html =~ "−1 120 шт."
    assert html =~ "На складе"
    assert html =~ "120 шт. · 3 дня"
    assert html =~ "Маржа с единицы"
    assert html =~ "350 ₽"
    assert html =~ "Заказ от 15.12 · В пути"
    assert html =~ "600 шт."
    assert html =~ "Утром 07.01.2027"

    assert html =~ "Продажи по дням"
    assert html =~ "С 25.11 по 22.12"
    assert html =~ "С 28.10 по 24.11"
    assert html =~ "<b>22.12</b>"
    assert html =~ "<b>24.11</b>"
    assert html =~ "Ozon 31"
    assert html =~ "Wildberries 12"
    assert html =~ "<strong>43</strong>"
    assert html =~ "Ozon 22"
    assert html =~ "Wildberries 10"
    assert html =~ "<strong>32</strong>"
    assert html =~ ~s(type="range")
    assert html =~ ~s(min="0")
    assert html =~ ~s(max="27")
    assert html =~ ~s(aria-label="День на графике")

    points = Regex.scan(~r/<polyline[^>]*points="([^"]*)"/, html, capture: :all_but_first)

    assert length(points) == 2

    for [line] <- points do
      assert line |> String.split(" ", trim: true) |> length() == 28
    end

    assert html =~ "616"
    assert html =~ "784"
    assert html =~ "+168 (+27,3%)"
    assert html =~ "22 / 28"
    assert html =~ "280"
    assert html =~ "336"
    assert html =~ "+56 (+20%)"
    assert html =~ "10 / 12"
    assert html =~ "896"
    assert html =~ "1 120"
    assert html =~ "+224 (+25%)"
    assert html =~ "32 / 40"
    assert html =~ "Типичный день показывает медиану за 28 дней."
  end

  test "vanilla and bergamot pages explain why there is no risk", %{conn: conn} do
    prepare_baseline!()

    {:ok, _view, vanilla} = live(authed_conn(conn), "/products/black_vanilla")
    assert vanilla =~ "Чёрная ваниль"
    assert vanilla =~ "Риска дефицита нет"
    assert vanilla =~ "Оставить заказ без изменений."
    assert vanilla =~ "при ожидаемом спросе 300 шт."
    assert vanilla =~ "Типичный спрос и прогноз с учётом праздников"
    assert vanilla =~ "20 шт./день"
    assert vanilla =~ "300 шт."
    assert vanilla =~ "Останется 120 шт."
    assert vanilla =~ "0 ₽"

    assert vanilla =~
             "Год назад до и после Нового года спрос оставался на уровне базы, 20 шт. в день."

    assert vanilla =~ "22.12 · Разовая акция"
    assert vanilla =~ "Весь прирост за период пришёлся на один день"
    assert vanilla =~ "<b>22.12</b>"
    assert vanilla =~ "Ozon 60"
    assert vanilla =~ "Wildberries 40"
    assert vanilla =~ "<strong>100</strong>"
    assert vanilla =~ "Ozon 12"
    assert vanilla =~ "Wildberries 8"
    assert vanilla =~ "<strong>20</strong>"
    assert vanilla =~ "336"
    assert vanilla =~ "384"
    assert vanilla =~ "+48 (+14,3%)"
    assert vanilla =~ "12 / 13,71"
    assert vanilla =~ "224"
    assert vanilla =~ "256"
    assert vanilla =~ "+32 (+14,3%)"
    assert vanilla =~ "8 / 9,14"
    assert vanilla =~ "560"
    assert vanilla =~ "640"
    assert vanilla =~ "+80 (+14,3%)"
    assert vanilla =~ "20 / 22,86"
    assert vanilla =~ "420 шт. · 21 день"
    assert vanilla =~ "Заказ от 15.12 · В пути"
    assert vanilla =~ "300 шт."

    {:ok, _view, bergamot} = live(authed_conn(build_conn()), "/products/bergamot")
    assert bergamot =~ "Бергамот"
    assert bergamot =~ "Риска дефицита нет"
    assert bergamot =~ "Оставить заказ без изменений."
    assert bergamot =~ "при ожидаемом спросе 225 шт."
    assert bergamot =~ "Нет полной истории за прошлый сезон. Прогноз по типичному спросу"
    assert bergamot =~ "Типичный спрос"
    assert bergamot =~ "15 шт./день"
    assert bergamot =~ "225 шт."
    assert bergamot =~ "Останется 135 шт."
    assert bergamot =~ "0 ₽"
    assert bergamot =~ "360 шт. · 24 дня"
    assert bergamot =~ "Заказ от 15.12 · В пути"
    assert bergamot =~ "280"
    assert bergamot =~ "140"
    assert bergamot =~ "420"
    assert bergamot =~ "0 (0%)"
    assert bergamot =~ "10 / 10"
    assert bergamot =~ "5 / 5"
    assert bergamot =~ "15 / 15"
    refute bergamot =~ "Разовая акция"
  end

  test "day is selected through range input for click, touch and keyboard", %{conn: conn} do
    prepare_baseline!()
    {:ok, view, html} = live(authed_conn(conn), "/products/white_musk")

    assert html =~ "<b>22.12</b>"
    assert qty_input_value(html) in ["", nil]

    html = view |> form("#day-form", %{"day" => "0"}) |> render_change()
    assert html =~ "<b>25.11</b>"
    assert html =~ "<b>28.10</b>"
    assert html =~ "Ozon 25"
    assert html =~ "Ozon 22"
    assert html =~ "Wildberries 12"
    assert html =~ "<strong>37</strong>"
    assert html =~ "<strong>32</strong>"
    assert html =~ ~s(value="0")
    refute html =~ "<b>22.12</b>"

    html = view |> form("#day-form", %{"day" => "27"}) |> render_change()
    assert html =~ "<b>22.12</b>"
    assert html =~ "<b>24.11</b>"
    assert html =~ ~s(value="27")

    _ = view |> form("#day-form", %{"day" => "3"}) |> render_change()
    _ = view |> form("#day-form", %{"day" => "17"}) |> render_change()
    html = view |> form("#day-form", %{"day" => "0"}) |> render_change()
    assert html =~ "<b>25.11</b>"
    assert html =~ ~s(value="0")
    refute html =~ "<b>22.12</b>"
  end

  test "settings return preserves day, entered quantity and receipt result", %{conn: conn} do
    prepare_baseline!()
    {:ok, view, html} = live(authed_conn(conn), "/products/white_musk")
    key = operation_key(html)

    html = view |> form("#receipt", %{"qty" => "600"}) |> render_change()
    assert qty_input_value(html) == "600"

    html = view |> form("#day-form", %{"day" => "0"}) |> render_change()
    assert html =~ "<b>25.11</b>"

    settings = view |> element("#settings") |> render_click()
    assert settings =~ "Настройки ИИ-аналитика"
    html = view |> element("#back") |> render_click()
    assert html =~ "К сводке"
    assert qty_input_value(html) == "600"
    assert html =~ "<b>25.11</b>"
    assert operation_key(html) == key

    html =
      render_submit(view, "receipt_submit", %{"qty" => "600", "operation_key" => key})

    assert html =~ "На склад принято 600 шт."
    assert html =~ "Вердикт ИИ-аналитика после приёмки"
    assert html =~ "На складе 720 шт."

    view |> element("#settings") |> render_click()
    html = view |> element("#back") |> render_click()
    assert html =~ "На склад принято 600 шт."
    assert html =~ "<b>25.11</b>"
    assert qty_input_value(html) in ["", nil]
  end

  test "invalid quantities show an error and keep all data unchanged", %{conn: conn} do
    prepare_baseline!()
    {:ok, view, html} = live(authed_conn(conn), "/products/white_musk")
    key = operation_key(html)
    baseline_analyses = Repo.aggregate(Analysis, :count)

    for value <- ["", "три", "0", "1,5", "-5"] do
      html = render_submit(view, "receipt_submit", %{"qty" => value, "operation_key" => key})
      assert html =~ "Введите целое число штук больше нуля."
      assert (qty_input_value(html) || "") == value
      assert html =~ "120 шт. · 3 дня"
      refute html =~ "На склад принято"

      assert Repo.aggregate(Receipt, :count) == 0
      assert Repo.aggregate(Analysis, :count) == baseline_analyses
      assert FakeApi.count() == 0
      assert Inventory.snapshot().stocks["white_musk"] == 120
    end
  end

  test "storage failure keeps entered quantity and retry with same key succeeds", %{conn: conn} do
    prepare_baseline!()
    {:ok, view, html} = live(authed_conn(conn), "/products/white_musk")
    key = operation_key(html)

    Application.put_env(:expim, :fault_mode, "receipt_write")
    html = render_submit(view, "receipt_submit", %{"qty" => "600", "operation_key" => key})
    assert html =~ "Приёмка не сохранена. Попробуйте ещё раз."
    assert qty_input_value(html) == "600"
    assert html =~ "120 шт. · 3 дня"
    assert Repo.aggregate(Receipt, :count) == 0
    assert FakeApi.count() == 0

    Application.put_env(:expim, :fault_mode, nil)
    html = render_submit(view, "receipt_submit", %{"qty" => "600", "operation_key" => key})
    assert html =~ "На склад принято 600 шт."
    assert Repo.aggregate(Receipt, :count) == 1
    assert FakeApi.count() == 1
  end

  test "repeated operation key from UI leaves one journal entry and one request", %{conn: conn} do
    prepare_baseline!()
    {:ok, view, html} = live(authed_conn(conn), "/products/white_musk")
    key = operation_key(html)

    html = render_submit(view, "receipt_submit", %{"qty" => "600", "operation_key" => key})
    assert html =~ "На склад принято 600 шт."
    assert Repo.aggregate(Receipt, :count) == 1
    assert FakeApi.count() == 1

    html = render_submit(view, "receipt_submit", %{"qty" => "600", "operation_key" => key})
    assert html =~ "На склад принято 600 шт."
    assert Repo.aggregate(Receipt, :count) == 1
    assert FakeApi.count() == 1
  end

  test "boundary receipt 240 shows deficit 270, risk 94 500 and shortage 30.12", %{conn: conn} do
    prepare_baseline!()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 240, "boundary-240")
    FakeApi.reset()
    {:ok, _view, product} = live(authed_conn(conn), "/products/white_musk")
    assert product =~ "270 шт. до начала продаж 30.12"
    assert product =~ "94 500 ₽"
    {:ok, _view, summary} = live(authed_conn(build_conn()), "/summary")
    assert summary =~ "94 500 ₽"
    assert summary =~ "1 140 шт."
  end

  test "boundary receipt 480 shows deficit 30, risk 10 500 and shortage 06.01", %{conn: conn} do
    prepare_baseline!()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 480, "boundary-480")
    FakeApi.reset()
    {:ok, _view, product} = live(authed_conn(conn), "/products/white_musk")
    assert product =~ "30 шт. до начала продаж 06.01"
    assert product =~ "10 500 ₽"
    {:ok, _view, summary} = live(authed_conn(build_conn()), "/summary")
    assert summary =~ "10 500 ₽"
    assert summary =~ "1 380 шт."
  end

  test "boundary receipt 510 covers demand with zero leftover and no risk card", %{conn: conn} do
    prepare_baseline!()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 510, "boundary-510")
    FakeApi.reset()
    {:ok, _view, product} = live(authed_conn(conn), "/products/white_musk")
    assert product =~ "Останется 30 шт."
    assert product =~ "Останется 0 шт."
    assert product =~ "Риска дефицита нет"
    {:ok, _view, summary} = live(authed_conn(build_conn()), "/summary")
    assert summary =~ "1 410 шт."
    assert summary =~ "0 из 3"
    refute summary =~ "class=\"panel attention\""
    refute summary =~ "Под риском"
  end

  test "receipt 100 updates product and summary in second tab after response", %{conn: _conn} do
    prepare_baseline!()
    Application.put_env(:expim, :analyst_sync, false)
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 350})

    token = Ecto.UUID.generate()
    {:ok, summary, _} = live(authed_conn(build_conn(), token), "/summary")
    {:ok, product, product_html} = live(authed_conn(build_conn(), token), "/products/white_musk")
    op_key = operation_key(product_html)

    html = render_submit(product, "receipt_submit", %{"qty" => "100", "operation_key" => op_key})
    assert html =~ "На склад принято 100 шт."
    assert html =~ "ИИ-аналитик заново оценивает риск до поставки. На складе 220 шт."
    assert html =~ "Дефицит 410 шт. · 27.12"
    refute html =~ "На складе 120 шт. при ожидаемом спросе 630 шт."

    summary_html = wait_render(summary, "Обновляем рекомендацию.")
    assert summary_html =~ "1 000 шт."
    assert summary_html =~ "1 из 3"
    assert summary_html =~ "143 500 ₽"
    refute summary_html =~ "510 из заказанных 600"

    wait_until(fn -> FakeApi.count() >= 1 end)
    product_html = wait_render(product, "Вердикт ИИ-аналитика после приёмки")
    assert product_html =~ "Есть риск дефицита"
    assert product_html =~ "410 шт. до начала продаж 27.12"

    assert product_html =~
             "Уточнить у поставщика, можно ли получить 410 шт. до начала продаж 27.12."

    assert product_html =~ "оставшиеся 190 шт."
    assert product_html =~ "+100 шт."
    assert product_html =~ "На складе 220 шт."
    assert product_html =~ ~r/Анализ от \d{2}\.\d{2}\.\d{4} в \d{2}:\d{2} МСК/
    [_, caption_time] = Regex.run(~r/Анализ от ([0-9.]+ в [0-9:]+) МСК/, product_html)

    summary_html = wait_render(summary, "410 из заказанных 600")
    assert summary_html =~ "143 500 ₽"
    assert summary_html =~ "27.12"

    settings_html = product |> element("#settings") |> render_click()
    assert settings_html =~ "Актуален"
    assert settings_html =~ "220 шт."
    assert settings_html =~ "420 шт."
    assert settings_html =~ "360 шт."
    assert settings_html =~ "Подготовлен · #{caption_time} по Москве"
  end

  test "receipt 600 removes risk cards even while waiting and shows no-risk verdict", %{
    conn: _conn
  } do
    prepare_baseline!()
    Application.put_env(:expim, :analyst_sync, false)
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 350})

    token = Ecto.UUID.generate()
    {:ok, summary, _} = live(authed_conn(build_conn(), token), "/summary")
    {:ok, product, product_html} = live(authed_conn(build_conn(), token), "/products/white_musk")
    op_key = operation_key(product_html)

    html = render_submit(product, "receipt_submit", %{"qty" => "600", "operation_key" => op_key})
    assert html =~ "На склад принято 600 шт."
    assert html =~ "ИИ-аналитик заново оценивает риск до поставки. На складе 720 шт."
    assert html =~ "Остаток к поставке"
    assert html =~ "Останется 90 шт."
    refute html =~ "Есть риск дефицита"

    summary_html = wait_render(summary, "1 500 шт.")
    assert summary_html =~ "0 из 3"
    assert summary_html =~ "+600 шт."
    refute summary_html =~ "class=\"panel attention\""
    refute summary_html =~ "Под риском"
    refute summary_html =~ "178 500"
    refute summary_html =~ "143 500"

    product_html = wait_render(product, "Вердикт ИИ-аналитика после приёмки")
    assert product_html =~ "Риска дефицита нет"
    assert product_html =~ "На складе 720 шт."
    assert product_html =~ "+600 шт."
    assert product_html =~ "останется 90 шт."
    assert product_html =~ "При типичном спросе"
    assert product_html =~ "18 дней"
    assert product_html =~ "Оставить заказ без изменений."
    assert product_html =~ "Заказ от 15.12 · В пути"
    assert product_html =~ "600 шт."
    refute product_html =~ "Ускорить"
    refute product_html =~ "повторно"

    summary_html = render(summary)
    refute summary_html =~ "class=\"panel attention\""
    refute summary_html =~ "Под риском"
  end

  test "receipt 600 while API is unavailable keeps calculations and no cards", %{conn: conn} do
    prepare_baseline!()
    FakeApi.set_mode(%{"mode" => "error"})
    {:ok, summary, _} = live(authed_conn(build_conn()), "/summary")
    {:ok, product, html} = live(authed_conn(conn), "/products/white_musk")
    key = operation_key(html)

    html = render_submit(product, "receipt_submit", %{"qty" => "600", "operation_key" => key})
    assert html =~ "На склад принято 600 шт."
    assert html =~ "ИИ-аналитик недоступен. Расчёты доступны без рекомендаций."
    assert html =~ "Останется 90 шт."
    refute html =~ "Есть риск дефицита"

    summary_html = wait_render(summary, "1 500 шт.")
    assert summary_html =~ "0 из 3"
    assert summary_html =~ "+600 шт."
    refute summary_html =~ "class=\"panel attention\""
    refute summary_html =~ "Под риском"
    refute summary_html =~ "178 500"
  end

  test "manipulated response after +100 is rejected and calculations remain on both screens", %{
    conn: _conn
  } do
    prepare_baseline!()
    Application.put_env(:expim, :analyst_sync, false)

    FakeApi.set_mode(%{
      "mode" => "substitution",
      "field" => "comment",
      "values" => "both"
    })

    token = Ecto.UUID.generate()
    {:ok, summary, _} = live(authed_conn(build_conn(), token), "/summary")
    {:ok, product, product_html} = live(authed_conn(build_conn(), token), "/products/white_musk")
    op_key = operation_key(product_html)

    render_submit(product, "receipt_submit", %{"qty" => "100", "operation_key" => op_key})

    product_html = wait_render(product, "Не удалось подтвердить рекомендации по данным.")
    assert product_html =~ "Показываем только расчёты."
    assert product_html =~ "410 шт."
    assert product_html =~ "27.12"
    assert product_html =~ "143 500 ₽"
    refute product_html =~ "Получить 380 шт. до начала продаж 28.12."
    refute product_html =~ "Узнайте сегодня, можно ли получить 380"

    summary_html = wait_render(summary, "Не удалось подтвердить рекомендации по данным.")
    assert summary_html =~ "143 500 ₽"
    assert summary_html =~ "Комментарий ИИ-аналитика"
    assert summary_html =~ "1 000 шт."
    refute summary_html =~ "510 из заказанных 600"
    refute summary_html =~ "380"
  end

  test "reset in another tab clears stale receipt confirmation while settings return keeps it", %{
    conn: _conn
  } do
    prepare_baseline!()
    token = Ecto.UUID.generate()
    {:ok, product, html} = live(authed_conn(build_conn(), token), "/products/white_musk")
    key = operation_key(html)

    html = render_submit(product, "receipt_submit", %{"qty" => "600", "operation_key" => key})
    assert html =~ "На склад принято 600 шт."

    # settings roundtrip with the receipt still present preserves the result
    view_settings = product |> element("#settings") |> render_click()
    assert view_settings =~ "Настройки ИИ-аналитика"
    html = product |> element("#back") |> render_click()
    assert html =~ "На склад принято 600 шт."

    {:ok, summary, _} = live(authed_conn(build_conn(), token), "/summary")
    summary |> element("#restore") |> render_click()
    summary |> element("#confirm-reset") |> render_click()

    html = wait_render(product, "120 шт. · 3 дня")
    refute html =~ "На склад принято 600 шт."
    assert html =~ "120 шт. · 3 дня"
  end
end
