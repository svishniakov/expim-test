defmodule Expim.AnalystFlowTest do
  use Expim.DataCase

  alias Expim.{Analysis, Analyst, Inventory, Repo}
  alias Expim.Test.FakeApi

  defp sync!, do: Application.put_env(:expim, :analyst_sync, true)
  defp async!, do: Application.put_env(:expim, :analyst_sync, false)

  defp clear_analyses do
    Repo.delete_all(Analysis)
  end

  test "request body has exact system prompt, one summary for three products and no secrets" do
    sync!()
    assert {:ok, _} = Analyst.bootstrap()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "body-op")

    requests = FakeApi.requests()
    assert length(requests) == 2

    for request <- requests do
      body = request["body"]
      refute is_nil(body)
      assert body["model"] == "deepseek-flash"
      assert body["stream"] == false
      assert body["response_format"] == %{"type" => "json_object"}
      assert body["reasoning_effort"] == "low"
      assert body["max_tokens"] == 8192

      [system, user] = body["messages"]
      assert system["role"] == "system"
      assert system["content"] == Analyst.system_prompt()
      assert user["role"] == "user"
      assert user["content"] =~ "ДАННЫЕ_JSON:"
      assert user["content"] =~ "basis и changes"
      assert user["content"] =~ "summary_comment и action"
      assert user["content"] =~ "только числа истории продаж"
      assert user["content"] =~ "только дата первой нехватки"
      assert user["content"] =~ "31.12, 01.01, 06.01, 07.01"
      assert user["content"] =~ "ровно 12 ключей"
      assert user["content"] =~ "first_shortage и summary_comment оба строго null"
      assert user["content"] =~ ~s(не строка "null")
      assert user["content"] =~ "В forecast.selected нет полей verdict, action_kind, expedite_qty"
      assert user["content"] =~ "Нули в числовых полях допустимы"
      refute user["content"] =~ "|"

      data = FakeApi.extract_data(body)
      assert length(data["products"]) == 3
      assert Enum.map(data["products"], & &1["id"]) == ["white_musk", "black_vanilla", "bergamot"]
      refute Map.has_key?(data, "journal")
      refute Map.has_key?(data, "receipts")

      white = Enum.find(data["products"], &(&1["id"] == "white_musk"))
      vanilla = Enum.find(data["products"], &(&1["id"] == "black_vanilla"))
      bergamot = Enum.find(data["products"], &(&1["id"] == "bergamot"))

      assert white["sales"]["previous_period"]["typical_day"] == %{
               "ozon" => 22,
               "wildberries" => 10,
               "total" => 32
             }

      assert white["sales"]["current_period"]["typical_day"] == %{
               "ozon" => 28,
               "wildberries" => 12,
               "total" => 40
             }

      refute Map.has_key?(white["sales"], "weekly_totals")
      assert Enum.map(white["sales"]["weekly_dynamics"], & &1["total"]) == [259, 273, 287, 301]
      assert Enum.map(white["sales"]["weekly_dynamics"], & &1["avg_daily"]) == [37, 39, 41, 43]
      assert Enum.map(vanilla["sales"]["weekly_dynamics"], & &1["total"]) == [140, 140, 140, 220]
      assert Enum.map(bergamot["sales"]["weekly_dynamics"], & &1["total"]) == [105, 105, 105, 105]

      for product <- data["products"] do
        weeks = product["sales"]["weekly_dynamics"]
        assert length(weeks) == 4

        for week <- weeks do
          assert Enum.sort(Map.keys(week)) ==
                   ["avg_daily", "from", "ozon", "to", "total", "week", "wildberries"]
        end

        assert Enum.sum(Enum.map(weeks, & &1["total"])) ==
                 product["sales"]["current_period"]["total"]
      end

      raw_body = Jason.encode!(body)
      refute raw_body =~ "test-api-key"
      refute raw_body =~ "\"secret\""
      refute raw_body =~ "operation_key"
      refute raw_body =~ "\"login\""
      refute raw_body =~ "\"password\""
    end
  end

  test "API failures produce unavailable or invalid verdicts and distinct states" do
    sync!()
    Application.put_env(:expim, :api_timeout_ms, 300)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)

    cases = [
      {"error", "unavailable"},
      {"disconnect", "unavailable"},
      {"empty", "invalid"},
      {"empty_content", "invalid"},
      {"truncated", "invalid"},
      {"incomplete", "invalid"},
      {"bad_verdict", "invalid"},
      {"bad_action_kind", "invalid"},
      {"bad_number", "invalid"},
      {"bad_date", "invalid"}
    ]

    for {mode, expected} <- cases do
      clear_analyses()
      FakeApi.reset()
      FakeApi.set_mode(%{"mode" => mode})

      assert {:ok, %{analysis: analysis}} = Analyst.bootstrap(),
             "bootstrap failed in mode #{mode}"

      assert analysis.status == expected,
             "mode #{mode} expected #{expected}, got #{analysis.status}"

      snapshot = Inventory.snapshot()
      assert snapshot.status == String.to_atom(expected)
      assert is_binary(Inventory.status_message(snapshot.status))
    end

    clear_analyses()
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "drip", "delay_ms" => 600})
    started = System.monotonic_time(:millisecond)
    assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
    elapsed = System.monotonic_time(:millisecond) - started
    assert analysis.status == "unavailable"
    assert elapsed < 590
    wait_until(fn -> FakeApi.completed() >= 1 end, 2_000)
  end

  test "late receipt response from previous receipt does not replace fresh state" do
    sync!()
    assert {:ok, _} = Analyst.bootstrap()
    FakeApi.reset()
    async!()
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 400})

    assert {:ok, %{analysis: old_analysis}} =
             Inventory.create_receipt("white_musk", 100, "late-1")

    wait_until(fn -> FakeApi.count() >= 1 end)

    FakeApi.set_mode(%{"mode" => "correct"})

    assert {:ok, %{analysis: fresh_analysis}} =
             Inventory.create_receipt("white_musk", 10, "late-2")

    wait_until(fn -> Repo.get(Analysis, fresh_analysis.id).status == "ready" end)

    wait_until(fn -> Repo.get(Analysis, old_analysis.id).status == "ready" end, 3_000)

    snapshot = Inventory.snapshot()
    assert snapshot.current_analysis.id == fresh_analysis.id
    result = Inventory.result_for(snapshot, "white_musk")
    assert result["deficit"] == 400
    assert result["summary_comment"] =~ "400"
    refute result["summary_comment"] =~ "410"
  end

  test "late response from restored receipt cannot appear after new receipt 600" do
    sync!()
    assert {:ok, _} = Analyst.bootstrap()
    FakeApi.reset()
    async!()
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 400})

    assert {:ok, %{analysis: deleted_analysis}} =
             Inventory.create_receipt("white_musk", 100, "restore-late-1")

    wait_until(fn -> FakeApi.count() >= 1 end)
    assert {:ok, _} = Inventory.restore_demo()
    assert Repo.get(Analysis, deleted_analysis.id) == nil

    FakeApi.set_mode(%{"mode" => "correct"})

    assert {:ok, %{analysis: fresh_analysis}} =
             Inventory.create_receipt("white_musk", 600, "restore-late-2")

    wait_until(fn -> Repo.get(Analysis, fresh_analysis.id).status == "ready" end)
    wait_until(fn -> FakeApi.completed() >= 2 end, 3_000)
    Process.sleep(50)

    assert Repo.get(Analysis, deleted_analysis.id) == nil
    assert FakeApi.count() == 2
    last_body = FakeApi.requests() |> List.last() |> Map.get("body")
    last_data = FakeApi.extract_data(last_body)
    assert Enum.find(last_data["products"], &(&1["id"] == "white_musk"))["stock"] == 720

    snapshot = Inventory.snapshot()
    assert snapshot.current_analysis.id == fresh_analysis.id
    assert snapshot.totals.stock == 1500
    result = Inventory.result_for(snapshot, "white_musk")
    assert result["verdict"] == "Риска дефицита нет"
    assert result["leftover"] == 90
  end

  test "default request timeout is 120 seconds" do
    Application.delete_env(:expim, :api_timeout_ms)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)
    assert Expim.Analyst.Client.timeout_ms() == 120_000
  end

  test "restart with ready analysis makes no new request and preserves state" do
    sync!()
    assert {:ok, _} = Analyst.bootstrap()

    assert {:ok, %{analysis: receipt_analysis}} =
             Inventory.create_receipt("white_musk", 600, "restart-op")

    assert FakeApi.count() == 2

    assert {:ok, %{created: false, analysis: same}} = Analyst.bootstrap()
    assert same.id == receipt_analysis.id
    assert FakeApi.count() == 2
    snapshot = Inventory.snapshot()
    assert snapshot.totals.stock == 1500
    assert length(snapshot.receipts) == 1
    assert Inventory.result_for(snapshot, "white_musk")["leftover"] == 90
  end

  test "restore with changed demo facts sends exactly one new request" do
    sync!()
    assert {:ok, %{analysis: baseline}} = Analyst.bootstrap()

    baseline
    |> Ecto.Changeset.change(state_key: "old-fingerprint")
    |> Repo.update!()

    FakeApi.reset()
    assert {:ok, %{analysis: fresh, created: true}} = Inventory.restore_demo()
    assert fresh.status == "ready"
    assert fresh.id != baseline.id
    assert FakeApi.count() == 1
    assert Inventory.snapshot().current_analysis.id == fresh.id
  end

  test "transit quantity near demand and forecast words passes through the HTTP double at 120, 220 and 720" do
    sync!()
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "f15_correct"})

    assert {:ok, %{analysis: baseline}} = Analyst.bootstrap()
    assert baseline.status == "ready"

    assert Inventory.result_for(Inventory.snapshot(), "white_musk")["basis"] ==
             "На складе 120 шт. При спросе 630 партия 600 шт. придёт только 07.01, с 25.12 не хватит 510 шт."

    assert {:ok, %{analysis: analysis_220}} =
             Inventory.create_receipt("white_musk", 100, "f15-100")

    assert analysis_220.status == "ready"

    assert Inventory.result_for(Inventory.snapshot(), "white_musk")["basis"] ==
             "На складе 220 шт. При спросе 630 партия 600 шт. придёт только 07.01, с 27.12 не хватит 410 шт."

    assert {:ok, %{created: false}} = Inventory.restore_demo()

    assert {:ok, %{analysis: analysis_720}} =
             Inventory.create_receipt("white_musk", 600, "f15-600")

    assert analysis_720.status == "ready"

    assert Inventory.result_for(Inventory.snapshot(), "white_musk")["basis"] ==
             "На складе 720 шт. При спросе 630 партия 600 шт. придёт только 07.01, остаток 90 шт."
  end

  test "prompt rules cover no-risk nulls and the all-zero deficit scenario" do
    payload =
      Inventory.build_payload(%{"white_musk" => 720, "black_vanilla" => 420, "bergamot" => 360})

    body = Analyst.request_body(payload)
    [_system, user] = body["messages"]

    assert user["content"] =~
             "Если deficit = 0 (риска нет), first_shortage и summary_comment оба строго null"

    assert user["content"] =~ "expedite_qty — deficit при deficit > 0 и 0 при deficit = 0"
    assert user["content"] =~ "Нули в числовых полях допустимы"

    response = FakeApi.correct_response(body)

    expected_keys =
      ~w(id verdict action_kind deficit leftover first_shortage risk expedite_qty basis action changes summary_comment)

    for product <- response["products"] do
      assert Enum.sort(Map.keys(product)) == Enum.sort(expected_keys)
      assert product["first_shortage"] == nil
      assert product["summary_comment"] == nil
      assert product["deficit"] == 0
      assert product["expedite_qty"] == 0
    end

    assert {:ok, result} = Expim.Analyst.Validator.validate(response, payload)
    assert Enum.all?(Map.values(result), &(&1["verdict"] == "Риска дефицита нет"))
  end
end
