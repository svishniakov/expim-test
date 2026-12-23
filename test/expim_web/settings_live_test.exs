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
    assert html =~ Plug.HTML.html_escape(Analyst.system_prompt())
    assert html =~ "Роль"
    assert html =~ "ИИ-аналитик"
    assert html =~ "Что проверяет ИИ-аналитик"

    assert html =~
             "По каждому товару: хватит ли запаса до поставки, что влияет на спрос и что делать с заказом."

    refute html =~ "лишний запас"
    refute html =~ "неопределённость прогноза"

    assert html =~ "Что получает ИИ-аналитик"
    assert html =~ "По каждому аромату передаём средние продажи в день за два периода"
    assert html =~ "Запас и закупки"
    assert html =~ "Запас на складе, размер заказа, принятое из него и остаток в пути."
    assert html =~ "Прогноз"
    assert html =~ "Когда обновляется анализ"
    assert html =~ "Просмотр и повторная отправка той же приёмки не расходуют запросы."

    assert html =~
             "ИИ-аналитик автоматически получает только сводные демоданные. Каждый запрос может быть платным."

    assert html =~ "Последний полный анализ"
    assert html =~ "Актуален"
    assert html =~ ~r/Подготовлен · \d{2}\.\d{2}\.\d{4} в \d{2}:\d{2} по Москве/
    assert html =~ "Остатки на 23.12.2026"
    assert html =~ "120\u00a0шт."
    assert html =~ "325\u00a0шт."
    assert html =~ "Ход анализа"
    refute html =~ "Смоделировать"
    refute html =~ "09:00"
    assert html =~ "360\u00a0шт."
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
    {:ok, view, _html} = live(authed_conn(build_conn(), token), "/products/white_musk")
    op_key = view |> element("#receive") |> render_click() |> operation_key()

    waiting_html =
      render_submit(view, "receipt_submit", %{"qty" => "100", "operation_key" => op_key})

    assert waiting_html =~ "Приняли 100\u00a0шт. сверх заказа"
    assert waiting_html =~ "Приёмка записана"
    wait_until(fn -> FakeApi.count() >= 1 end)

    settings_html = view |> element("#settings") |> render_click()
    assert settings_html =~ "Настройки ИИ-аналитика"
    assert settings_html =~ "Устарел"
    assert settings_html =~ "120\u00a0шт."
    refute settings_html =~ "Актуален"

    settings_html = wait_render(view, "Актуален")
    assert settings_html =~ "220\u00a0шт."
    assert settings_html =~ "325\u00a0шт."
    assert settings_html =~ "360\u00a0шт."
    refute settings_html =~ "Устарел"
    assert_no_provider_names(settings_html)

    [_, settings_time] =
      Regex.run(~r/Подготовлен · ([^<]+) по Москве/, settings_html)

    product_html = view |> element("#back") |> render_click()
    assert product_html =~ "Обновлено #{String.trim(settings_time)} МСК"
    assert product_html =~ "Приняли 100\u00a0шт. сверх заказа"
    assert product_html =~ "Есть риск дефицита"
    assert product_html =~ "410\u00a0шт. из 600\u00a0шт. в пути, к утру 27 декабря"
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
    assert settings_html =~ "820\u00a0шт."
    assert settings_html =~ "Подготовлен · #{expected_time} по Москве"
    refute settings_html =~ "Устарел"
    refute settings_html =~ "220\u00a0шт."

    wait_until(fn -> Repo.get(Analysis, old.id).status == "ready" end, 4_000)
    Process.sleep(100)

    settings_html = wait_render(settings, "Актуален")
    assert settings_html =~ "820\u00a0шт."
    assert settings_html =~ "Подготовлен · #{expected_time} по Москве"
    refute settings_html =~ "Устарел"
    refute settings_html =~ "220\u00a0шт."

    product_html = wait_render(product, "Риска дефицита нет")
    assert product_html =~ "Приняли 600\u00a0шт. сверх заказа"
    assert product_html =~ "Запаса хватает до поставки, спрос ровный."
    assert product_html =~ "останется <b>190\u00a0шт."
    refute product_html =~ "не хватит 410"

    snapshot = Inventory.snapshot()
    assert snapshot.current_analysis.id == fresh.id
    assert snapshot.last_ready_analysis.id == fresh.id
  end
end
