defmodule ExpimWeb.SettingsLiveTest do
  use ExpimWeb.ConnCase

  alias Expim.{Analysis, Analyst, Clock, Inventory, Repo}
  alias Expim.Test.FakeApi

  defp prepare_baseline! do
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
    FakeApi.reset()
    analysis
  end

  defp assert_no_provider_names(html) do
    refute html =~ "DeepSeek"
    refute html =~ "Flash"
    refute html =~ "deepseek-flash"
  end

  test "settings are read-only, show role, prompt, data, updates and last analysis", %{conn: conn} do
    prepare_baseline!()
    {:ok, _view, html} = live(authed_conn(conn), "/settings")

    assert html =~ "<title>EXPIM Control</title>"
    assert html =~ "Настройки ИИ-аналитика"
    assert html =~ "Только для чтения"
    assert html =~ "Системный промпт"
    assert html =~ Analyst.system_prompt()
    assert html =~ "Роль"
    assert html =~ "ИИ-аналитик"
    assert html =~ "Приоритеты"

    assert html =~
             String.trim(
               "Сначала ближайшая нехватка товара и маржа под риском. Затем лишний запас и неопределённость прогноза."
             )

    assert html =~ "Что получает ИИ-аналитик"
    assert html =~ "По каждому аромату передаём продажи по площадкам за два периода"
    assert html =~ "Запас и закупки"
    assert html =~ "Остатки, даты и объёмы заказов и поступлений"
    assert html =~ "Прогноз"
    assert html =~ "Когда обновляется анализ"
    assert html =~ "Просмотр и повторная отправка той же приёмки не расходуют запросы."

    assert html =~
             "ИИ-аналитик автоматически получает только сводные демоданные. Каждый запрос может быть платным."

    assert html =~ "Последний анализ"
    assert html =~ "Актуален"
    assert html =~ ~r/Подготовлен · \d{2}\.\d{2}\.\d{4} в \d{2}:\d{2} по Москве/
    assert html =~ "Срез · 23.12.2026"
    assert html =~ "120 шт."
    assert html =~ "420 шт."
    assert html =~ "360 шт."
    refute html =~ "Устарел"
    refute html =~ "<input"
    refute html =~ "<textarea"
    refute html =~ "<form"
    assert_no_provider_names(html)
  end

  test "settings show absence of analysis before first result", %{conn: conn} do
    {:ok, _view, html} = live(authed_conn(conn), "/settings")
    assert html =~ "Готового анализа пока нет"
    refute html =~ "Актуален"
    refute html =~ "Устарел"
    assert html =~ "ИИ-аналитик"
    assert_no_provider_names(html)
    assert FakeApi.count() == 0
  end

  test "settings mark old analysis stale then show actual result and same time as product", %{
    conn: _conn
  } do
    prepare_baseline!()
    Application.put_env(:expim, :analyst_sync, false)
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 350})

    token = Ecto.UUID.generate()
    {:ok, view, product_html} = live(authed_conn(build_conn(), token), "/products/white_musk")
    op_key = operation_key(product_html)

    waiting_html =
      render_submit(view, "receipt_submit", %{"qty" => "100", "operation_key" => op_key})

    assert waiting_html =~ "На склад принято 100 шт."
    assert waiting_html =~ "ИИ-аналитик заново оценивает риск до поставки. На складе 220 шт."
    wait_until(fn -> FakeApi.count() >= 1 end)

    settings_html = view |> element("#settings") |> render_click()
    assert settings_html =~ "Настройки ИИ-аналитика"
    assert settings_html =~ "Устарел"
    assert settings_html =~ "120 шт."
    refute settings_html =~ "Актуален"

    settings_html = wait_render(view, "Актуален")
    assert settings_html =~ "220 шт."
    assert settings_html =~ "420 шт."
    assert settings_html =~ "360 шт."
    refute settings_html =~ "Устарел"
    assert_no_provider_names(settings_html)

    [_, settings_time] =
      Regex.run(~r/Подготовлен · ([^<]+) по Москве/, settings_html)

    product_html = view |> element("#back") |> render_click()
    assert product_html =~ "Вердикт ИИ-аналитика после приёмки"
    assert product_html =~ "Анализ от #{String.trim(settings_time)} МСК"
    assert product_html =~ "+100 шт."
    assert product_html =~ "На складе 220 шт."
    assert product_html =~ "На склад принято 100 шт."
    assert product_html =~ "Есть риск дефицита"
    assert product_html =~ "410 шт. до начала продаж 27.12"
    assert FakeApi.count() == 1
  end

  test "provider and model names do not appear on any screen or state", %{conn: _conn} do
    prepare_baseline!()

    {:ok, _summary, summary_html} = live(authed_conn(build_conn()), "/summary")
    {:ok, _product, product_html} = live(authed_conn(build_conn()), "/products/white_musk")
    {:ok, _settings, settings_html} = live(authed_conn(build_conn()), "/settings")

    for html <- [summary_html, product_html, settings_html] do
      assert_no_provider_names(html)
      assert html =~ "ИИ-аналитик"
      refute html =~ "ИИ аналитик"
    end

    Repo.delete_all(Analysis)
    Application.put_env(:expim, :api_key, nil)
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, _} = Analyst.bootstrap()
    {:ok, _summary, unconfigured_summary} = live(authed_conn(build_conn()), "/summary")

    {:ok, _product, unconfigured_product} =
      live(authed_conn(build_conn()), "/products/white_musk")

    for html <- [unconfigured_summary, unconfigured_product] do
      assert_no_provider_names(html)
      assert html =~ "ИИ-аналитик не настроен. Расчёты доступны без рекомендаций."
    end

    Repo.delete_all(Analysis)
    Application.put_env(:expim, :api_key, "test-api-key")
    FakeApi.set_mode(%{"mode" => "empty"})
    assert {:ok, _} = Analyst.bootstrap()
    {:ok, _summary, invalid_summary} = live(authed_conn(build_conn()), "/summary")
    {:ok, _product, invalid_product} = live(authed_conn(build_conn()), "/products/white_musk")

    for html <- [invalid_summary, invalid_product] do
      assert_no_provider_names(html)
      assert html =~ "Не удалось подтвердить рекомендации по данным. Показываем только расчёты."
    end
  end

  test "summary card label and receipt verdict caption use required wording", %{conn: conn} do
    prepare_baseline!()
    {:ok, _summary, summary_html} = live(authed_conn(conn), "/summary")
    assert summary_html =~ "Комментарий ИИ-аналитика"

    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "caption-op")
    FakeApi.reset()
    {:ok, _product, product_html} = live(authed_conn(build_conn()), "/products/white_musk")
    assert product_html =~ "Вердикт ИИ-аналитика после приёмки"
    refute product_html =~ "DeepSeek"
  end

  test "late +100 response does not override actual +600 analysis in settings or product", %{
    conn: _conn
  } do
    prepare_baseline!()
    Application.put_env(:expim, :analyst_sync, false)
    Application.put_env(:expim, :api_timeout_ms, 3_000)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 1500})

    assert {:ok, %{analysis: old}} =
             Inventory.create_receipt("white_musk", 100, "late-settings-100")

    wait_until(fn -> FakeApi.count() >= 1 end)

    FakeApi.set_mode(%{"mode" => "correct"})

    assert {:ok, %{analysis: fresh}} =
             Inventory.create_receipt("white_musk", 600, "late-settings-600")

    wait_until(fn -> Repo.get(Analysis, fresh.id).status == "ready" end)
    assert Repo.get(Analysis, old.id).status == "pending"

    token = Ecto.UUID.generate()
    {:ok, settings, _} = live(authed_conn(build_conn(), token), "/settings")
    {:ok, product, _} = live(authed_conn(build_conn(), token), "/products/white_musk")

    settings_html = wait_render(settings, "Актуален")
    fresh_record = Repo.get!(Analysis, fresh.id)
    expected_time = Clock.format_datetime(fresh_record.completed_at)
    assert settings_html =~ "820 шт."
    assert settings_html =~ "Подготовлен · #{expected_time} по Москве"
    refute settings_html =~ "Устарел"
    refute settings_html =~ "220 шт."

    wait_until(fn -> Repo.get(Analysis, old.id).status == "ready" end, 4_000)
    Process.sleep(100)

    settings_html = wait_render(settings, "Актуален")
    assert settings_html =~ "820 шт."
    assert settings_html =~ "Подготовлен · #{expected_time} по Москве"
    refute settings_html =~ "Устарел"
    refute settings_html =~ "220 шт."

    product_html = wait_render(product, "Вердикт ИИ-аналитика после приёмки")
    assert product_html =~ "Риска дефицита нет"
    assert product_html =~ "На складе 820 шт."
    assert product_html =~ "останется 190 шт."
    refute product_html =~ "410"

    snapshot = Inventory.snapshot()
    assert snapshot.current_analysis.id == fresh.id
    assert snapshot.last_ready_analysis.id == fresh.id
  end
end
