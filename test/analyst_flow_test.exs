defmodule Expim.AnalystFlowTest do
  use Expim.DataCase

  alias Expim.{Analysis, Analyst, Inventory, Repo}
  alias Expim.Test.FakeApi

  defp sync!, do: Application.put_env(:expim, :analyst_sync, true)
  defp async!, do: Application.put_env(:expim, :analyst_sync, false)

  defp clear_analyses do
    Repo.delete_all(Analysis)
  end

  test "one event sends one request for three products with the exact system prompt" do
    sync!()
    assert {:ok, _} = Analyst.bootstrap()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "body-op")
    assert {:ok, %{existing: true}} = Inventory.create_receipt("white_musk", 600, "body-op")

    requests = FakeApi.requests()
    assert length(requests) == 2

    for request <- requests do
      body = request["body"]
      assert body["model"] == "deepseek-flash"
      assert body["stream"] == false
      assert body["response_format"] == %{"type" => "json_object"}
      assert body["thinking"] == %{"type" => "disabled"}
      assert body["max_tokens"] == 2048
      refute Map.has_key?(body, "reasoning_effort")

      [system, user] = body["messages"]
      assert system == %{"role" => "system", "content" => Analyst.system_prompt()}
      assert user["role"] == "user"
      refute user["content"] =~ "\n"

      data = FakeApi.extract_data(body)
      assert Enum.map(data["products"], & &1["id"]) == ["white_musk", "black_vanilla", "bergamot"]

      raw_body = Jason.encode!(body)

      for secret <- ["test-api-key", "secret", "operation_key", "body-op", "login", "password"] do
        refute raw_body =~ secret
      end
    end
  end

  test "attempt failures give no conclusions for any product" do
    sync!()
    Application.put_env(:expim, :api_timeout_ms, 300)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)

    cases = [
      {"error", "unavailable"},
      {"disconnect", "unavailable"},
      {"empty", "invalid"},
      {"empty_content", "invalid"},
      {"truncated", "invalid"},
      {"finish_length", "invalid"},
      {"invalid_json", "invalid"},
      {"non_object_json", "invalid"},
      {"invalid_envelope", "invalid"}
    ]

    for {mode, expected} <- cases do
      clear_analyses()
      FakeApi.reset()
      FakeApi.set_mode(%{"mode" => mode})

      assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
      assert analysis.status == expected, "mode #{mode} got #{analysis.status}"
      assert analysis.result_json == nil

      snapshot = Inventory.snapshot()
      assert snapshot.status == String.to_atom(expected)
      assert snapshot.results == %{}
      assert FakeApi.count() == 1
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
    delayed_text!("Поздний вывод прежней приёмки.")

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
    refute Inventory.result_for(snapshot, "white_musk")["basis"] =~ "Поздний"
  end

  test "late response from restored receipt cannot appear after new receipt 600" do
    sync!()
    assert {:ok, _} = Analyst.bootstrap()
    FakeApi.reset()
    async!()
    delayed_text!("Поздний вывод удалённой приёмки.")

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
    assert snapshot.totals.stock == 1405
    result = Inventory.result_for(snapshot, "white_musk")
    assert result["verdict"] == "Риска дефицита нет"
    refute result["basis"] =~ "Поздний"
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
    assert snapshot.totals.stock == 1405
    assert length(snapshot.receipts) == 1
    assert Inventory.result_for(snapshot, "white_musk")["action_kind"] == "keep"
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

  defp delayed_text!(text) do
    FakeApi.set_mode(%{
      "mode" => "text",
      "product" => "white_musk",
      "text" => text,
      "delay_ms" => 400
    })
  end
end
