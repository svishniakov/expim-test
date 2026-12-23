defmodule ExpimWeb.PartialAnalysisTest do
  use ExpimWeb.ConnCase

  alias Expim.{Analysis, Analyst, Inventory, Repo}
  alias Expim.Test.FakeApi

  @vanilla "Чёрная ваниль"
  @rejected_text "Ложный вывод 999 шт."

  defp sync!, do: Application.put_env(:expim, :analyst_sync, true)

  defp async! do
    Application.put_env(:expim, :analyst_sync, false)
    Application.put_env(:expim, :api_timeout_ms, 5_000)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)
  end

  defp baseline! do
    sync!()
    assert {:ok, _} = Analyst.bootstrap()
    FakeApi.reset()
  end

  defp reject!(products, extra \\ %{}) do
    FakeApi.set_mode(
      Map.merge(%{"mode" => "text", "product" => products, "text" => @rejected_text}, extra)
    )
  end

  defp partial!(products \\ "black_vanilla") do
    baseline!()
    reject!(products)

    assert {:ok, %{analysis: analysis}} =
             Inventory.create_receipt("white_musk", 100, "partial-" <> products, "order")

    assert analysis.status == "invalid"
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
    |> String.replace(" .", ".")
    |> String.trim()
  end

  defp results, do: Inventory.snapshot().results

  defp requested(index \\ -1) do
    FakeApi.requests()
    |> Enum.at(index)
    |> Map.fetch!("body")
    |> FakeApi.extract_data()
    |> Map.fetch!("products")
    |> Enum.map(& &1["id"])
  end

  test "a rejected product leaves the other conclusions, their calculations and a retry" do
    partial!()

    white = open("/products/white_musk")
    card = text(white, "#analyst-card")
    assert card =~ "Есть риск дефицита"
    assert card =~ "Продажи устойчиво растут, до поставки товара не хватит."

    assert card =~
             "Расчёт приложения Запросить раньше: 410 шт. из 500 шт. в пути, к утру 27 декабря. Срок с поставщиком не подтверждён"

    assert card =~ ~r/Обновлено \d{2}\.\d{2}\.\d{4} в \d{2}:\d{2} МСК/
    refute has_element?(white, "#retry-analysis")

    purchase = text(white, ".purchase")
    assert purchase =~ "220 шт."
    assert purchase =~ "630 шт."
    assert purchase =~ "143 500 ₽"

    vanilla = open("/products/black_vanilla")
    card = text(vanilla, "#analyst-card")
    assert card =~ "Не удалось подтвердить рекомендации по данным."
    assert card =~ "Выводы по другим товарам сохранены."
    assert has_element?(vanilla, "#retry-analysis")
    assert text(vanilla, ".purchase") =~ "325 шт."

    for day <- ~w(01 10 11 18 22) do
      assert has_element?(vanilla, "#pick-2026-12-" <> day)
    end

    for day <- ~w(10 11) do
      vanilla |> element("#pick-2026-12-" <> day) |> render_click()
      assert text(vanilla, "#read-day") =~ "1 190 ₽"
    end

    for view <- [white, vanilla, open(), open("/settings")] do
      refute render(view) =~ "Ложный вывод"
    end
  end

  test "the summary, header and settings describe the partial result in every tab" do
    partial!()

    for _reload <- 1..2 do
      summary = open()
      assert has_element?(summary, ~s(#settings[data-state="partial"]))

      assert has_element?(
               summary,
               ~s(#settings[title="ИИ-аналитик: выводы есть не по всем товарам"])
             )

      block = text(summary, ".action-card .smart")
      assert block =~ "Спрос растёт быстрее запаса."

      assert block =~
               "Нет вывода по товару «#{@vanilla}». Откройте его, чтобы повторить анализ."

      settings = open("/settings")
      progress = text(settings, "#progress")
      assert progress =~ "Все три товара Выводы готовы по 2 из 3 товаров"
      assert progress =~ ~r/Белый мускус Вывод готов · \d{2}\.\d{2}\.\d{4}/
      assert progress =~ "#{@vanilla} Ответ отклонён"
      assert progress =~ ~r/Бергамот Вывод готов/

      last = text(settings, "#last")
      assert last =~ "Последний полный анализ"
      assert last =~ "Устарел"
      assert last =~ "120 шт."
    end
  end

  test "two missing products are both named in the summary" do
    partial!("black_vanilla,bergamot")
    block = text(open(), ".action-card .smart")
    assert block =~ "Нет вывода по товару «#{@vanilla}»."
    assert block =~ "Нет вывода по товару «Бергамот»."
    assert text(open("/settings"), "#progress") =~ "по 1 из 3 товаров"
  end

  test "the risk card without its own conclusion shows the state of that product" do
    partial!("white_musk")
    block = text(open(), ".action-card .smart")
    assert block =~ "Не удалось подтвердить рекомендации по данным."
    assert block =~ "Откройте товар, чтобы повторить анализ."
    refute block =~ "Нет вывода по товару"
  end

  test "retry asks only for missing products, keeps accepted ones and completes them" do
    first = partial!("black_vanilla,bergamot")
    accepted = results()
    assert Map.keys(accepted) == ["white_musk"]

    async!()
    reject!("black_vanilla,bergamot", %{"delay_ms" => 300})

    one = open("/products/black_vanilla")
    two = open("/products/black_vanilla")
    summary = open()
    settings = open("/settings")

    one |> element("#retry-analysis") |> render_click()
    render_click(one, "retry", %{"id" => first.id})
    render_click(two, "retry", %{"id" => first.id})

    refute has_element?(one, "#retry-analysis")
    assert results() == accepted
    assert has_element?(one, ~s(#analyst-card[data-state="waiting"]))
    assert text(summary, ".action-card .smart") =~ "Анализ товара «#{@vanilla}» идёт."
    assert text(summary, ".action-card .smart") =~ "Спрос растёт быстрее запаса."
    assert text(settings, "#progress") =~ "по 1 из 3 товаров"
    assert text(settings, "#progress") =~ "#{@vanilla} Анализ идёт"
    assert text(open("/products/white_musk"), "#analyst-card") =~ "Есть риск дефицита"

    wait_until(fn -> Inventory.snapshot().status == :invalid end)
    assert FakeApi.count() == 1
    assert requested() == ["black_vanilla", "bergamot"]
    assert results() == accepted
    wait_until(fn -> has_element?(two, "#retry-analysis") end)

    FakeApi.set_mode(%{"mode" => "error"})
    two |> element("#retry-analysis") |> render_click()
    wait_until(fn -> Inventory.snapshot().status == :unavailable end)
    assert results() == accepted
    wait_until(fn -> render(one) =~ "ИИ-аналитик недоступен." end)

    FakeApi.set_mode(%{"mode" => "correct"})
    one |> element("#retry-analysis") |> render_click()
    wait_until(fn -> Inventory.snapshot().status == :ready end)

    complete = results()
    assert map_size(complete) == 3
    assert complete["white_musk"] == accepted["white_musk"]
    assert requested() == ["black_vanilla", "bergamot"]
    assert FakeApi.count() == 3
    assert Inventory.snapshot().last_ready_analysis.id == Inventory.snapshot().current_analysis.id
    wait_until(fn -> has_element?(settings, ~s(#progress[data-state="ready"])) end)
    refute text(settings, "#progress") =~ "из 3"
    assert text(settings, "#last") =~ "Актуален"
  end

  test "a new receipt during a retry hides everything and the late answer stays hidden" do
    first = partial!()
    async!()
    reject!("white_musk", %{"delay_ms" => 400})
    assert {:ok, retry} = Inventory.retry_analysis(first.id)
    wait_until(fn -> FakeApi.count() == 1 end)

    FakeApi.set_mode(%{"mode" => "correct", "delay_ms" => 900})

    assert {:ok, %{analysis: fresh}} =
             Inventory.create_receipt("white_musk", 500, "during-retry")

    view = open("/products/white_musk")
    assert results() == %{}
    refute text(view, "#analyst-card") =~ "Есть риск дефицита"

    wait_until(fn -> Repo.get(Analysis, retry.id).status != "pending" end)
    assert results() == %{}

    wait_until(fn -> Inventory.snapshot().status == :ready end, 5_000)
    assert Inventory.snapshot().current_analysis.id == fresh.id
    assert requested() == ["white_musk", "black_vanilla", "bergamot"]
    assert FakeApi.count() == 2
    assert results()["white_musk"]["verdict"] == "Риска дефицита нет"
  end

  test "restart keeps a partial result and sends nothing" do
    partial!()
    accepted = results()

    assert {:ok, %{created: false}} = Analyst.bootstrap()
    assert FakeApi.count() == 0
    assert results() == accepted
  end

  test "restart during a retry keeps accepted conclusions and offers the retry again" do
    first = partial!()
    accepted = results()
    async!()
    FakeApi.set_mode(%{"mode" => "correct", "delay_ms" => 400})
    assert {:ok, retry} = Inventory.retry_analysis(first.id)
    wait_until(fn -> FakeApi.count() == 1 end)

    assert {:ok, %{created: false}} = Analyst.bootstrap()
    wait_until(fn -> FakeApi.completed() == 1 end)
    Process.sleep(50)

    assert Repo.get(Analysis, retry.id).status == "interrupted"
    assert results() == accepted
    assert FakeApi.count() == 1

    vanilla = open("/products/black_vanilla")
    assert text(vanilla, "#analyst-card") =~ "ИИ-аналитик недоступен."
    assert has_element?(vanilla, "#retry-analysis")

    sync!()
    vanilla |> element("#retry-analysis") |> render_click()
    assert requested() == ["black_vanilla"]
    assert Inventory.snapshot().status == :ready
  end

  test "restart after a complete failure sends one request" do
    sync!()
    FakeApi.set_mode(%{"mode" => "error"})
    assert {:ok, _} = Analyst.bootstrap()
    FakeApi.reset()

    assert {:ok, %{created: true}} = Analyst.bootstrap()
    assert FakeApi.count() == 1
  end

  test "reset returns to the partial result of those stocks without a request" do
    sync!()
    reject!("black_vanilla")
    assert {:ok, %{analysis: partial}} = Analyst.bootstrap()
    accepted = results()
    FakeApi.reset()

    assert {:ok, _} = Inventory.create_receipt("bergamot", 10, "before-reset")
    assert map_size(results()) == 3
    FakeApi.reset()

    assert {:ok, %{created: false, analysis: restored}} = Inventory.restore_demo()
    assert restored.id == partial.id
    assert results() == accepted
    assert FakeApi.count() == 0
    assert text(open("/products/bergamot"), "#analyst-card") =~ "Риска дефицита нет"
  end

  test "without a key accepted conclusions stay and no retry or hint is offered" do
    partial!()
    Application.put_env(:expim, :api_key, nil)

    assert {:ok, %{created: false}} = Analyst.bootstrap()

    vanilla = open("/products/black_vanilla")
    assert text(vanilla, "#analyst-card") =~ "Выводы по другим товарам сохранены."
    refute has_element?(vanilla, "#retry-analysis")

    block = text(open(), ".action-card .smart")
    assert block =~ "Нет вывода по товару «#{@vanilla}»."
    refute block =~ "повторить"
    assert FakeApi.count() == 0
  end

  test "the calculation line follows the state of the order" do
    baseline!()
    white = open("/products/white_musk")

    assert text(white, ".app-calc") =~
             "Запросить раньше: 510 шт. из 600 шт. в пути, к утру 25 декабря. Срок с поставщиком не подтверждён"

    assert text(open("/products/black_vanilla"), ".app-calc") =~
             "В пути 300 шт., поставка 7 января"

    assert {:ok, _} = Inventory.create_receipt("white_musk", 510, "no-reserve", "extra")
    card = text(open("/products/white_musk"), "#analyst-card")
    assert card =~ "Запаса хватает без резерва."
    assert card =~ "Следите за продажами"
    assert card =~ "В пути 600 шт., поставка 7 января"

    assert {:ok, _} = Inventory.restore_demo()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "whole-order", "order")
    card = text(open("/products/white_musk"), "#analyst-card")
    assert card =~ "Расчёт приложения Заказ получен полностью"
    assert card =~ "проверяйте запас"
  end

  defp previous_version_attempt!(status, result) do
    stocks = Inventory.base_stocks()

    Repo.insert!(%Analysis{
      id: Ecto.UUID.generate(),
      kind: "baseline",
      state_key: Inventory.state_key_for([]),
      stocks_json: Jason.encode!(stocks),
      payload_json: Jason.encode!(Inventory.build_payload(stocks)),
      result_json: result && Jason.encode!(result),
      status: status,
      requested_at: ~U[2026-12-23 08:00:00.000000Z],
      completed_at: ~U[2026-12-23 08:00:19.000000Z]
    })
  end

  test "a ready analysis of the previous version is shown as it is without a request" do
    result =
      Map.new(~w(white_musk black_vanilla bergamot), fn id ->
        {id,
         %{
           "verdict" => "Есть риск дефицита",
           "action_kind" => "expedite",
           "deficit" => 510,
           "basis" => "Прежний вывод: 510 шт.",
           "action" => "Прежнее действие.",
           "changes" => "Прежние изменения.",
           "summary_comment" => "Прежний комментарий."
         }}
      end)

    previous_version_attempt!("ready", result)

    assert {:ok, %{created: false}} = Analyst.bootstrap()
    assert FakeApi.count() == 0

    card = text(open("/products/white_musk"), "#analyst-card")
    assert card =~ "Прежний вывод: 510 шт."
    assert card =~ "Обновлено 23.12.2026 в 11:00 МСК"
    assert text(open(), ".action-card .smart") =~ "Прежний комментарий."
  end

  test "a failed last attempt of the previous version sends one request at startup" do
    sync!()
    previous_version_attempt!("invalid", nil)

    assert {:ok, %{created: true}} = Analyst.bootstrap()
    assert {:ok, %{created: false}} = Analyst.bootstrap()
    assert FakeApi.count() == 1
  end

  test "settings show the exact system prompt sent to the model" do
    sync!()
    assert {:ok, _} = Analyst.bootstrap()
    [%{"body" => %{"messages" => [system, _user]}}] = FakeApi.requests()

    {:ok, _view, html} = live(authed_conn(build_conn()), "/settings")

    [shown] =
      html |> LazyHTML.from_document() |> LazyHTML.query(".prompt-body") |> Enum.to_list()

    assert LazyHTML.text(shown) == system["content"]
  end
end
