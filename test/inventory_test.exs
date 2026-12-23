defmodule Expim.InventoryTest do
  use Expim.DataCase

  alias Expim.{Analysis, Analyst, Clock, DemoData, Inventory, Receipt, Repo}
  alias Expim.Test.FakeApi

  defp sync! do
    Application.put_env(:expim, :analyst_sync, true)
  end

  defp prepare_baseline! do
    sync!()
    assert {:ok, %{created: true}} = Analyst.bootstrap()
  end

  test "bootstrap creates one baseline analysis and reuses it on restart" do
    sync!()
    assert FakeApi.count() == 0
    assert {:ok, %{created: true, analysis: analysis}} = Analyst.bootstrap()
    assert analysis.status == "ready"
    assert FakeApi.count() == 1

    snapshot = Inventory.snapshot()
    assert snapshot.status == :ready
    assert snapshot.current_analysis.id == analysis.id
    assert Inventory.result_for(snapshot, "white_musk")["verdict"] == "Есть риск дефицита"
    assert Inventory.result_for(snapshot, "white_musk")["summary_comment"] =~ "510"
    assert Inventory.result_for(snapshot, "black_vanilla")["verdict"] == "Риска дефицита нет"

    assert {:ok, %{created: false, analysis: same}} = Analyst.bootstrap()
    assert same.id == analysis.id
    assert FakeApi.count() == 1
  end

  test "receipt 600 updates stock, summary, journal and analysis atomically" do
    prepare_baseline!()
    assert FakeApi.count() == 1

    assert {:ok, %{receipt: receipt, analysis: analysis, existing: false}} =
             Inventory.create_receipt("white_musk", 600, "op-600")

    assert receipt.qty == 600
    assert analysis.status == "ready"

    snapshot = Inventory.snapshot()
    assert snapshot.stocks == %{"white_musk" => 720, "black_vanilla" => 325, "bergamot" => 360}
    assert snapshot.totals.stock == 1405
    assert snapshot.totals.at_risk_count == 0
    assert length(snapshot.receipts) == 1
    assert snapshot.receipts |> hd() |> Map.get(:product_id) == "white_musk"
    assert snapshot.products |> Enum.find(&(&1.id == "white_musk")) |> Map.get(:at_risk) == false
    assert snapshot.products |> Enum.find(&(&1.id == "black_vanilla")) |> Map.get(:stock) == 325

    result = Inventory.result_for(snapshot, "white_musk")
    assert result["verdict"] == "Риска дефицита нет"
    assert result["leftover"] == 90
    assert result["risk"] == 0
    assert FakeApi.count() == 2
  end

  test "receipt 100 leaves deficit 410 and risk 143 500" do
    prepare_baseline!()

    assert {:ok, %{analysis: analysis}} = Inventory.create_receipt("white_musk", 100, "op-100")
    assert analysis.status == "ready"

    snapshot = Inventory.snapshot()
    white = Enum.find(snapshot.products, &(&1.id == "white_musk"))
    assert white.stock == 220
    assert white.selected.deficit == 410
    assert white.selected.risk == 143_500
    assert white.selected.first_shortage == "27.12"
    assert snapshot.totals.stock == 905
    assert snapshot.totals.at_risk_count == 1
    result = Inventory.result_for(snapshot, "white_musk")
    assert result["verdict"] == "Есть риск дефицита"
    assert result["deficit"] == 410
    assert result["summary_comment"] =~ "410"
    assert result["summary_comment"] =~ "27.12"
  end

  test "duplicate operation key returns previous result without new record or request" do
    prepare_baseline!()

    assert {:ok, %{receipt: first, analysis: analysis, existing: false}} =
             Inventory.create_receipt("white_musk", 600, "same-op")

    count_after_first = FakeApi.count()
    assert count_after_first == 2

    assert {:ok, %{receipt: same_receipt, analysis: same_analysis, existing: true}} =
             Inventory.create_receipt("white_musk", 600, "same-op")

    assert same_receipt.id == first.id
    assert same_analysis.id == analysis.id
    assert Repo.aggregate(Receipt, :count) == 1
    assert Repo.aggregate(Analysis, :count) == 2
    assert FakeApi.count() == count_after_first
  end

  test "concurrent duplicate submissions leave one journal entry and one request" do
    sync!()

    results =
      1..6
      |> Enum.map(fn _ ->
        Task.async(fn -> Inventory.create_receipt("white_musk", 600, "parallel-op") end)
      end)
      |> Enum.map(&Task.await(&1, 10_000))

    assert Enum.all?(results, &match?({:ok, %{}}, &1))
    assert Enum.count(results, &match?({:ok, %{existing: false}}, &1)) == 1
    assert Repo.aggregate(Receipt, :count) == 1
    assert Repo.aggregate(Analysis, :count) == 1
    assert FakeApi.count() == 1
  end

  test "storage failure rolls back receipt and preserves operation key for retry" do
    sync!()
    Application.put_env(:expim, :fault_mode, "receipt_write")

    assert {:error, :storage} = Inventory.create_receipt("white_musk", 600, "fault-op")
    assert Repo.aggregate(Receipt, :count) == 0
    assert Repo.aggregate(Analysis, :count) == 0
    assert FakeApi.count() == 0
    assert Inventory.snapshot().stocks["white_musk"] == 120

    Application.put_env(:expim, :fault_mode, nil)

    assert {:ok, %{receipt: receipt, existing: false}} =
             Inventory.create_receipt("white_musk", 600, "fault-op")

    assert receipt.qty == 600
    assert Repo.aggregate(Receipt, :count) == 1
    assert FakeApi.count() == 1
  end

  test "restore removes receipts and reuses ready baseline without new request" do
    prepare_baseline!()
    baseline = Inventory.snapshot().current_analysis
    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "op-restore")
    assert FakeApi.count() == 2

    assert {:ok, %{analysis: analysis, created: false}} = Inventory.restore_demo()
    assert analysis.id == baseline.id
    assert FakeApi.count() == 2
    assert Repo.aggregate(Receipt, :count) == 0
    assert Repo.aggregate(Analysis, :count) == 1

    snapshot = Inventory.snapshot()
    assert snapshot.totals.stock == 805
    assert snapshot.totals.at_risk_count == 1
    assert snapshot.receipts == []
    assert snapshot.status == :ready
    assert Inventory.result_for(snapshot, "white_musk")["deficit"] == 510
  end

  test "restore failure changes nothing" do
    prepare_baseline!()
    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "op-fail-restore")
    Application.put_env(:expim, :fault_mode, "restore_write")

    assert {:error, :storage} = Inventory.restore_demo()
    assert Repo.aggregate(Receipt, :count) == 1
    assert Inventory.snapshot().totals.stock == 1405

    Application.put_env(:expim, :fault_mode, nil)
    assert {:ok, %{created: false}} = Inventory.restore_demo()
    assert Inventory.snapshot().totals.stock == 805
  end

  test "restore with changed demo facts uses no old advice and sends one new request" do
    prepare_baseline!()
    baseline = Inventory.snapshot().current_analysis

    old_result = %{
      "white_musk" => %{
        "verdict" => "Есть риск дефицита",
        "summary_comment" => "СТАРЫЙ СОВЕТ",
        "basis" => "старое",
        "action" => "старое",
        "changes" => "старое"
      },
      "black_vanilla" => %{
        "verdict" => "Риска дефицита нет",
        "summary_comment" => nil,
        "basis" => "старое",
        "action" => "старое",
        "changes" => "старое"
      },
      "bergamot" => %{
        "verdict" => "Риска дефицита нет",
        "summary_comment" => nil,
        "basis" => "старое",
        "action" => "старое",
        "changes" => "старое"
      }
    }

    baseline
    |> Ecto.Changeset.change(
      state_key: "old-demo-facts-fingerprint",
      result_json: Jason.encode!(old_result),
      completed_at: DateTime.add(Clock.now(), -3600, :second)
    )
    |> Repo.update!()

    assert Inventory.result_for(Inventory.snapshot(), "white_musk") == nil
    assert Inventory.snapshot().status == :updating

    FakeApi.reset()
    assert {:ok, %{analysis: analysis, created: true}} = Inventory.restore_demo()
    assert analysis.status == "ready"
    assert analysis.state_key == Inventory.state_key_for([])
    assert FakeApi.count() == 1

    snapshot = Inventory.snapshot()
    assert snapshot.status == :ready
    assert snapshot.current_analysis.id == analysis.id
    result = Inventory.result_for(snapshot, "white_musk")
    refute result["summary_comment"] == "СТАРЫЙ СОВЕТ"
    assert result["summary_comment"] =~ "510"
    assert snapshot.last_ready_analysis.id == analysis.id
  end

  test "startup bootstrap handles pending interruption and changed demo facts" do
    sync!()

    pending = %Analysis{
      id: Ecto.UUID.generate(),
      kind: "baseline",
      state_key: Inventory.state_key_for([]),
      stocks_json: Jason.encode!(Inventory.base_stocks()),
      payload_json: Jason.encode!(Inventory.build_payload(Inventory.base_stocks())),
      status: "pending",
      requested_at: Clock.now()
    }

    Repo.insert!(pending)

    assert {:ok, %{created: true, analysis: analysis}} = Analyst.bootstrap()
    assert analysis.status == "ready"
    assert Repo.get(Analysis, pending.id).status == "interrupted"
    assert FakeApi.count() == 1

    old = Repo.get!(Analysis, analysis.id)

    old
    |> Ecto.Changeset.change(
      state_key: "previous-demo-facts",
      completed_at: DateTime.add(Clock.now(), -100, :second)
    )
    |> Repo.update!()

    FakeApi.reset()
    assert {:ok, %{created: true, analysis: fresh}} = Analyst.bootstrap()
    assert fresh.status == "ready"
    assert fresh.state_key == Inventory.state_key_for([])
    assert FakeApi.count() == 1
    assert Inventory.snapshot().current_analysis.id == fresh.id
  end

  test "missing API key shows unconfigured without sending a request" do
    sync!()
    Application.put_env(:expim, :api_key, nil)

    assert {:ok, %{created: true, analysis: analysis}} = Analyst.bootstrap()
    assert analysis.status == "unconfigured"
    assert FakeApi.count() == 0

    snapshot = Inventory.snapshot()
    assert snapshot.status == :unconfigured
    assert Inventory.result_for(snapshot, "white_musk") == nil

    assert {:ok, %{analysis: receipt_analysis}} =
             Inventory.create_receipt("white_musk", 100, "no-key-op")

    assert receipt_analysis.status == "unconfigured"
    assert FakeApi.count() == 0
    assert Inventory.snapshot().status == :unconfigured
  end

  test "startup after interrupted receipt wait prepares the analysis again" do
    sync!()
    Application.put_env(:expim, :api_key, nil)

    assert {:ok, %{analysis: pending}} =
             Inventory.create_receipt("white_musk", 600, "interrupted-receipt")

    assert pending.status == "unconfigured"

    pending
    |> Ecto.Changeset.change(status: "pending", error: nil, completed_at: nil)
    |> Repo.update!()

    Application.put_env(:expim, :api_key, "test-api-key")
    FakeApi.reset()
    assert {:ok, %{created: true, analysis: fresh}} = Analyst.bootstrap()
    assert fresh.status == "ready"
    assert fresh.kind == "receipt"
    assert fresh.qty == 600
    assert fresh.product_id == "white_musk"
    assert fresh.id != pending.id
    assert Repo.get(Analysis, pending.id).status == "interrupted"
    assert FakeApi.count() == 1
    assert Inventory.result_for(Inventory.snapshot(), "white_musk")["leftover"] == 90
  end

  test "demo fingerprint covers promo day sales and payload reflects them" do
    products = DemoData.products()
    original_fp = Inventory.demo_fingerprint(products)
    modified = modify_vanilla_promo(products, {70, 40})
    modified_fp = Inventory.demo_fingerprint(modified)

    assert original_fp != modified_fp
    assert Inventory.demo_fingerprint(DemoData.products()) == original_fp

    original_payload = Inventory.build_payload(Inventory.base_stocks(products), %{}, products)
    modified_payload = Inventory.build_payload(Inventory.base_stocks(modified), %{}, modified)

    original_vanilla = Enum.find(original_payload["products"], &(&1["id"] == "black_vanilla"))
    modified_vanilla = Enum.find(modified_payload["products"], &(&1["id"] == "black_vanilla"))

    assert original_vanilla["sales"]["current_period"]["total"] == 735
    assert List.last(original_vanilla["sales"]["promos"])["total_units"] == 100
    assert modified_vanilla["sales"]["current_period"]["total"] == 745
    assert List.last(modified_vanilla["sales"]["promos"])["total_units"] == 110
    assert List.last(modified_vanilla["sales"]["promos"])["ozon"] == 70
    assert modified_vanilla["stock"] == 315
  end

  test "startup with changed demo facts sends one new request and reuses analysis when unchanged" do
    sync!()
    assert {:ok, %{analysis: old}} = Analyst.bootstrap()
    assert FakeApi.count() == 1

    Application.put_env(
      :expim,
      :demo_products_override,
      modify_vanilla_promo(DemoData.products(), {70, 40})
    )

    on_exit(fn -> Application.delete_env(:expim, :demo_products_override) end)

    FakeApi.reset()
    assert {:ok, %{created: true, analysis: fresh}} = Analyst.bootstrap()
    assert fresh.status == "ready"
    assert fresh.state_key == Inventory.state_key_for([])
    assert fresh.state_key != old.state_key
    assert fresh.id != old.id
    assert FakeApi.count() == 1

    snapshot = Inventory.snapshot()
    assert snapshot.current_analysis.id == fresh.id
    assert snapshot.last_ready_analysis.id == fresh.id
    assert snapshot.stocks["black_vanilla"] == 315
    assert Inventory.result_for(snapshot, "black_vanilla")["verdict"] == "Риска дефицита нет"

    FakeApi.reset()
    assert {:ok, %{created: false, analysis: same}} = Analyst.bootstrap()
    assert same.id == fresh.id
    assert FakeApi.count() == 0

    assert {:ok, %{created: false, analysis: restored}} = Inventory.restore_demo()
    assert restored.id == fresh.id
    assert FakeApi.count() == 0
  end

  test "restore with changed demo facts sends one new request and reuses unchanged baseline" do
    sync!()
    assert {:ok, %{analysis: old}} = Analyst.bootstrap()
    FakeApi.reset()

    Application.put_env(
      :expim,
      :demo_products_override,
      modify_vanilla_promo(DemoData.products(), {70, 40})
    )

    on_exit(fn -> Application.delete_env(:expim, :demo_products_override) end)

    assert {:ok, %{created: true, analysis: fresh}} = Inventory.restore_demo()
    assert fresh.status == "ready"
    assert fresh.id != old.id
    assert fresh.state_key == Inventory.state_key_for([])
    assert FakeApi.count() == 1
    snapshot = Inventory.snapshot()
    assert snapshot.current_analysis.id == fresh.id
    assert snapshot.last_ready_analysis.id == fresh.id
    assert snapshot.stocks["black_vanilla"] == 315

    FakeApi.reset()
    assert {:ok, %{created: false, analysis: same}} = Inventory.restore_demo()
    assert same.id == fresh.id
    assert FakeApi.count() == 0
  end

  defp modify_vanilla_promo(products, sales) do
    Enum.map(products, fn
      %{id: "black_vanilla"} = product ->
        {earlier, [last]} = Enum.split(product.promos, -1)
        %{product | promos: earlier ++ [%{last | sales: sales}]}

      product ->
        product
    end)
  end
end
