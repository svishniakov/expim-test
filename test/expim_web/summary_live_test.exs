defmodule ExpimWeb.SummaryLiveTest do
  use ExpimWeb.ConnCase

  alias Expim.{Analysis, Analyst, Clock, Inventory, Repo}
  alias Expim.Test.FakeApi

  defp prepare_baseline! do
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
    FakeApi.reset()
    analysis
  end

  defp insert_pending_analysis do
    payload = Inventory.build_payload(Inventory.base_stocks())

    Repo.insert!(%Analysis{
      id: Ecto.UUID.generate(),
      kind: "baseline",
      state_key: Inventory.state_key_for([]),
      stocks_json: Jason.encode!(Inventory.base_stocks()),
      payload_json: Jason.encode!(payload),
      status: "pending",
      requested_at: Clock.now()
    })
  end

  test "initial summary shows three KPIs, one risk card and empty journal", %{conn: conn} do
    prepare_baseline!()
    {:ok, _view, html} = live(authed_conn(conn), "/summary")

    assert html =~ "Сводка"
    assert html =~ "Демоданные"
    assert html =~ "На начало 23.12.2026"
    assert html =~ "2 180 шт."
    assert html =~ "+16,2%"
    assert html =~ "1 876 шт."
    assert html =~ "С 25.11 по 22.12 против 1 876 шт. с 28.10 по 24.11"
    assert html =~ "900 шт."
    assert html =~ "1 из 3"
    assert html =~ "178 500 ₽"
    assert length(Regex.scan(~r/178 500 ₽/, html)) == 1
    assert html =~ "Комментарий ИИ-аналитика"
    assert html =~ "510 из заказанных 600"
    assert html =~ "Под риском"
    assert html =~ "1 120 шт."
    assert html =~ "640 шт."
    assert html =~ "420 шт."
    assert html =~ "630 шт."
    assert html =~ "300 шт."
    assert html =~ "225 шт."
    assert html =~ "Приёмок пока нет."
    refute html =~ "143 500"
    refute html =~ "может быть платным"
    refute html =~ "Основание"
    refute html =~ "Что может измениться"
    refute html =~ "id=\"receipt\""
    refute html =~ "Принять на склад"
  end

  test "card and each row open their product and back returns to summary", %{conn: conn} do
    prepare_baseline!()
    {:ok, view, _html} = live(authed_conn(conn), "/summary")

    html = view |> element("a.attention") |> render_click()
    assert html =~ "К сводке"
    assert html =~ "Белый мускус"
    assert html =~ "Есть риск дефицита"
    assert html =~ "Основание"
    assert html =~ "Действие"
    assert html =~ "Что может измениться"

    html = view |> element("#home") |> render_click()
    assert html =~ "Сводка"
    assert html =~ "Журнал приёмок"

    html = view |> element("a.product[data-item='black_vanilla']") |> render_click()
    assert html =~ "Чёрная ваниль"
    assert html =~ "Риска дефицита нет"
    assert html =~ "Оставить заказ без изменений."
    assert html =~ "при ожидаемом спросе 300 шт."

    html = view |> element("#home") |> render_click()
    assert html =~ "Сводка"

    html = view |> element("a.product[data-item='bergamot']") |> render_click()
    assert html =~ "Бергамот"
    assert html =~ "Риска дефицита нет"
    assert html =~ "Нет полной истории за прошлый сезон. Прогноз по типичному спросу"
  end

  test "navigation, refresh and relogin do not add requests", %{conn: conn} do
    prepare_baseline!()
    assert FakeApi.count() == 0

    conn = authed_conn(conn)
    {:ok, view, _html} = live(conn, "/summary")
    view |> element("a.attention") |> render_click()
    view |> element("#settings") |> render_click()
    view |> element("#back") |> render_click()
    view |> element("#home") |> render_click()
    assert FakeApi.count() == 0

    {:ok, _view2, _html} = live(authed_conn(build_conn()), "/summary")
    assert FakeApi.count() == 0

    {:ok, view3, _html} = live(login_conn(build_conn()), "/summary")
    assert render(view3) =~ "Сводка"
    assert FakeApi.count() == 0
  end

  test "preparing, unconfigured, unavailable and invalid give different explanations", %{
    conn: conn
  } do
    insert_pending_analysis()
    {:ok, _view, preparing} = live(authed_conn(conn), "/summary")
    assert preparing =~ "Готовим рекомендации."
    assert preparing =~ "178 500 ₽"

    Repo.delete_all(Analysis)
    Application.put_env(:expim, :api_key, nil)
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, _} = Analyst.bootstrap()
    {:ok, _view, unconfigured} = live(authed_conn(build_conn()), "/summary")
    assert unconfigured =~ "ИИ-аналитик не настроен. Расчёты доступны без рекомендаций."
    assert unconfigured =~ "178 500 ₽"

    Repo.delete_all(Analysis)
    Application.put_env(:expim, :api_key, "test-api-key")
    FakeApi.set_mode(%{"mode" => "error"})
    assert {:ok, _} = Analyst.bootstrap()
    {:ok, _view, unavailable} = live(authed_conn(build_conn()), "/summary")
    assert unavailable =~ "ИИ-аналитик недоступен. Расчёты доступны без рекомендаций."
    assert unavailable =~ "178 500 ₽"

    Repo.delete_all(Analysis)
    FakeApi.set_mode(%{"mode" => "bad_verdict"})
    assert {:ok, _} = Analyst.bootstrap()
    {:ok, _view, invalid} = live(authed_conn(build_conn()), "/summary")
    assert invalid =~ "Не удалось подтвердить рекомендации по данным. Показываем только расчёты."
    assert invalid =~ "178 500 ₽"
  end

  test "receipt 600 updates summary, removes cards and shows one journal entry", %{conn: conn} do
    prepare_baseline!()
    assert {:ok, %{receipt: receipt}} = Inventory.create_receipt("white_musk", 600, "summary-600")

    receipt
    |> Ecto.Changeset.change(inserted_at: ~U[2026-12-23 21:30:00.000000Z])
    |> Repo.update!()

    FakeApi.reset()

    {:ok, _view, html} = live(authed_conn(conn), "/summary")
    assert html =~ "1 500 шт."
    assert html =~ "0 из 3"
    assert html =~ "2 180 шт."
    refute html =~ "class=\"panel attention\""
    refute html =~ "Под риском"
    refute html =~ "178 500"
    assert html =~ "Дата и время"
    assert html =~ "Белый мускус"
    assert html =~ "+600 шт."
    assert html =~ "На начало 23.12.2026"
    assert html =~ "24.12.2026, 00:30"
    refute html =~ "23.12.2026,"
    assert html =~ "Принято, шт."
  end

  test "receipt 100 keeps one card with updated 143 500 sum and comment", %{conn: conn} do
    prepare_baseline!()

    assert {:ok, %{analysis: analysis}} =
             Inventory.create_receipt("white_musk", 100, "summary-100")

    assert analysis.status == "ready"
    FakeApi.reset()

    {:ok, _view, html} = live(authed_conn(conn), "/summary")
    assert html =~ "1 000 шт."
    assert html =~ "1 из 3"
    assert html =~ "143 500 ₽"
    assert html =~ "Комментарий ИИ-аналитика"
    assert html =~ "410 из заказанных 600"
    refute html =~ "178 500"
    assert html =~ "+100 шт."
  end

  test "reset dialog cancel, failure and confirmation behave as required", %{conn: conn} do
    prepare_baseline!()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "reset-ui")
    FakeApi.reset()
    {:ok, view, _html} = live(authed_conn(conn), "/summary")

    html = view |> element("#restore") |> render_click()
    assert html =~ "Восстановить демоданные?"
    assert html =~ "Остатки вернутся к исходным значениям. Журнал внеплановых приёмок очистится."
    assert html =~ ~s(phx-hook="ResetDialog")
    refute html =~ ~s(class="shade")
    html = view |> element("#cancel-reset") |> render_click()
    refute html =~ "id=\"reset-dialog\""
    assert html =~ "1 500 шт."
    assert html =~ "+600 шт."

    view |> element("#restore") |> render_click()
    Application.put_env(:expim, :fault_mode, "restore_write")
    html = view |> element("#confirm-reset") |> render_click()
    assert html =~ "Демоданные не изменились. Попробуйте ещё раз."
    assert html =~ "1 500 шт."
    assert html =~ "+600 шт."

    Application.put_env(:expim, :fault_mode, nil)
    html = view |> element("#confirm-reset") |> render_click()
    refute html =~ "id=\"reset-dialog\""
    assert html =~ "900 шт."
    assert html =~ "178 500 ₽"
    assert html =~ "1 из 3"
    assert html =~ "Приёмок пока нет."
    assert FakeApi.count() == 0
  end

  test "restore with changed demo facts hides old advice and launches one new request", %{
    conn: conn
  } do
    prepare_baseline!()
    baseline = Repo.one(Analysis)

    old_result =
      ["white_musk", "black_vanilla", "bergamot"]
      |> Map.new(fn id ->
        {id,
         %{
           "verdict" => "Есть риск дефицита",
           "summary_comment" => "СТАРЫЙ СОВЕТ",
           "basis" => "СТАРЫЙ СОВЕТ",
           "action" => "СТАРЫЙ СОВЕТ",
           "changes" => "СТАРЫЙ СОВЕТ"
         }}
      end)

    baseline
    |> Ecto.Changeset.change(
      state_key: "old-demo-facts",
      result_json: Jason.encode!(old_result),
      completed_at: DateTime.add(Clock.now(), -3600, :second)
    )
    |> Repo.update!()

    {:ok, view, html} = live(authed_conn(conn), "/summary")
    refute html =~ "СТАРЫЙ СОВЕТ"
    assert html =~ "Обновляем рекомендацию."

    Application.put_env(:expim, :analyst_sync, true)
    FakeApi.reset()
    view |> element("#restore") |> render_click()
    html = view |> element("#confirm-reset") |> render_click()
    refute html =~ "СТАРЫЙ СОВЕТ"
    assert html =~ "510 из заказанных 600"
    assert FakeApi.count() == 1
  end

  test "settings opened from summary return to summary", %{conn: conn} do
    prepare_baseline!()
    {:ok, view, _html} = live(authed_conn(conn), "/summary")

    settings = view |> element("#settings") |> render_click()
    assert settings =~ "Настройки ИИ-аналитика"
    assert settings =~ "Вернуться к аналитике"

    summary = view |> element("#back") |> render_click()
    assert summary =~ "Сводка"
    assert summary =~ "Журнал приёмок"
    assert summary =~ "1 876 шт."
  end

  test "receipt result survives page reload and repeated login", %{conn: conn} do
    prepare_baseline!()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "reload-op")
    FakeApi.reset()

    {:ok, _view, summary} = live(authed_conn(conn), "/summary")
    assert summary =~ "1 500 шт."
    assert summary =~ "+600 шт."
    assert summary =~ "0 из 3"

    {:ok, _view, after_login} = live(login_conn(build_conn()), "/summary")
    assert after_login =~ "1 500 шт."
    assert after_login =~ "+600 шт."
    assert FakeApi.count() == 0
  end
end
