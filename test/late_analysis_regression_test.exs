defmodule Expim.LateAnalysisRegressionTest do
  use ExpimWeb.ConnCase

  alias Expim.{Analysis, Analyst, Clock, Inventory, Repo}
  alias Expim.Test.FakeApi

  defp prepare_baseline! do
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
    FakeApi.reset()
    analysis
  end

  defp set_timeout(ms) do
    Application.put_env(:expim, :api_timeout_ms, ms)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)
  end

  test "late +100 during pending +600 stays out of last analysis until +600 is ready", %{
    conn: conn
  } do
    baseline = prepare_baseline!()
    Application.put_env(:expim, :analyst_sync, false)
    set_timeout(5_000)

    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 400})
    assert {:ok, %{analysis: old}} = Inventory.create_receipt("white_musk", 100, "reg-late-1")
    wait_until(fn -> FakeApi.count() >= 1 end)

    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 2_000})
    assert {:ok, %{analysis: fresh}} = Inventory.create_receipt("white_musk", 600, "reg-late-2")

    wait_until(fn -> Repo.get(Analysis, old.id).status == "ready" end, 2_000)
    assert Repo.get(Analysis, fresh.id).status == "pending"

    snapshot = Inventory.snapshot()
    assert snapshot.current_analysis.id == fresh.id
    assert snapshot.last_ready_analysis.id == baseline.id
    assert snapshot.last_ready_analysis.status == "ready"
    assert Jason.decode!(snapshot.last_ready_analysis.stocks_json)["white_musk"] == 120

    {:ok, _view, html} = live(authed_conn(conn), "/settings")
    assert html =~ "Устарел"
    assert html =~ "120\u00a0шт."
    refute html =~ "220\u00a0шт."

    wait_until(fn -> Repo.get(Analysis, fresh.id).status == "ready" end, 3_000)
    assert Inventory.snapshot().last_ready_analysis.id == fresh.id

    {:ok, _view2, html2} = live(authed_conn(build_conn()), "/settings")
    assert html2 =~ "Актуален"
    assert html2 =~ "820\u00a0шт."
    refute html2 =~ "Устарел"
    refute html2 =~ "220\u00a0шт."
  end

  test "late +100 after failed +600 stays hidden and does not return after bootstrap", %{
    conn: conn
  } do
    baseline = prepare_baseline!()
    Application.put_env(:expim, :analyst_sync, false)
    set_timeout(5_000)

    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 400})
    assert {:ok, %{analysis: old}} = Inventory.create_receipt("white_musk", 100, "reg-fail-1")
    wait_until(fn -> FakeApi.count() >= 1 end)

    FakeApi.set_mode(%{"mode" => "error"})
    assert {:ok, %{analysis: fresh}} = Inventory.create_receipt("white_musk", 600, "reg-fail-2")
    wait_until(fn -> Repo.get(Analysis, fresh.id).status == "unavailable" end)
    wait_until(fn -> Repo.get(Analysis, old.id).status == "ready" end, 2_000)

    snapshot = Inventory.snapshot()
    assert snapshot.last_ready_analysis.id == baseline.id
    assert snapshot.current_analysis.id == fresh.id
    assert snapshot.status == :unavailable

    {:ok, _view, html} = live(authed_conn(conn), "/settings")
    assert html =~ "Устарел"
    assert html =~ "120\u00a0шт."
    refute html =~ "220\u00a0шт."

    Application.put_env(:expim, :analyst_sync, true)
    FakeApi.set_mode(%{"mode" => "error"})
    assert {:ok, %{created: true, analysis: _failed_later}} = Analyst.bootstrap()

    snapshot2 = Inventory.snapshot()
    assert snapshot2.last_ready_analysis.id == baseline.id
    assert snapshot2.status == :unavailable

    {:ok, _view2, html2} = live(authed_conn(build_conn()), "/settings")
    assert html2 =~ "Устарел"
    assert html2 =~ "120\u00a0шт."
    refute html2 =~ "220\u00a0шт."
  end

  test "timely +100 remains visible as stale while +600 is pending", %{conn: conn} do
    prepare_baseline!()
    Application.put_env(:expim, :analyst_sync, false)
    set_timeout(5_000)

    FakeApi.set_mode(%{"mode" => "correct"})
    assert {:ok, %{analysis: old}} = Inventory.create_receipt("white_musk", 100, "reg-control-1")
    wait_until(fn -> Repo.get(Analysis, old.id).status == "ready" end)

    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 1_200})

    assert {:ok, %{analysis: fresh}} =
             Inventory.create_receipt("white_musk", 600, "reg-control-2")

    wait_until(fn -> FakeApi.count() >= 1 end)
    assert Repo.get(Analysis, fresh.id).status == "pending"

    snapshot = Inventory.snapshot()
    assert snapshot.last_ready_analysis.id == old.id
    assert Jason.decode!(snapshot.last_ready_analysis.stocks_json)["white_musk"] == 220

    {:ok, _view, html} = live(authed_conn(conn), "/settings")
    assert html =~ "Устарел"
    assert html =~ "220\u00a0шт."
    refute html =~ "120\u00a0шт."

    wait_until(fn -> Repo.get(Analysis, fresh.id).status == "ready" end, 3_000)
    assert Inventory.snapshot().last_ready_analysis.id == fresh.id
  end

  test "late initial analysis is hidden after receipt failure and returns after restore without request" do
    Application.put_env(:expim, :analyst_sync, false)
    set_timeout(5_000)
    FakeApi.reset()
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 400})

    assert {:ok, %{created: true, analysis: baseline}} = Analyst.bootstrap()
    wait_until(fn -> FakeApi.count() >= 1 end)

    FakeApi.set_mode(%{"mode" => "error"})

    assert {:ok, %{analysis: receipt_analysis}} =
             Inventory.create_receipt("white_musk", 100, "reg-late-baseline")

    wait_until(fn -> Repo.get(Analysis, receipt_analysis.id).status == "unavailable" end)
    wait_until(fn -> Repo.get(Analysis, baseline.id).status == "ready" end, 2_000)

    snapshot = Inventory.snapshot()
    assert snapshot.last_ready_analysis == nil
    assert snapshot.current_analysis.id == receipt_analysis.id

    {:ok, _view, html} = live(authed_conn(build_conn()), "/settings")
    assert html =~ "Готового анализа пока нет"
    refute html =~ "120\u00a0шт."

    requests_before_restore = FakeApi.count()
    assert {:ok, %{analysis: restored, created: false}} = Inventory.restore_demo()
    assert restored.id == baseline.id
    assert FakeApi.count() == requests_before_restore

    snapshot2 = Inventory.snapshot()
    assert snapshot2.last_ready_analysis.id == baseline.id
    assert snapshot2.current_analysis.id == baseline.id

    {:ok, _view2, html2} = live(authed_conn(build_conn()), "/settings")
    assert html2 =~ "Актуален"
    assert html2 =~ "120\u00a0шт."
  end

  test "finish waiting in the DB write queue gets a later completion time", %{conn: conn} do
    set_timeout(5_000)
    Application.put_env(:expim, :api_key, nil)
    Application.put_env(:expim, :analyst_sync, true)

    assert {:ok, %{analysis: unpending}} =
             Inventory.create_receipt("white_musk", 100, "reg-queue-old")

    old =
      unpending
      |> Ecto.Changeset.change(
        status: "pending",
        completed_at: nil,
        error: nil,
        requested_at: Clock.now()
      )
      |> Repo.update!()

    result = %{"note" => "old"}

    {:ok, {task, newer}} =
      Repo.transaction(fn ->
        task = Task.async(fn -> Analyst.finish(old.id, "ready", nil, result) end)
        Process.sleep(150)

        assert {:ok, %{analysis: newer}} =
                 Inventory.create_receipt("white_musk", 600, "reg-queue-new")

        {task, newer}
      end)

    Task.await(task, 5_000)

    assert Repo.get(Analysis, old.id).status == "ready"
    assert Repo.get(Analysis, old.id).completed_at >= newer.requested_at

    snapshot = Inventory.snapshot()
    assert snapshot.current_analysis.id == newer.id
    assert snapshot.last_ready_analysis == nil

    {:ok, _view, html} = live(authed_conn(conn), "/settings")
    assert html =~ "Готового анализа пока нет"
    refute html =~ "220\u00a0шт."
  end
end
