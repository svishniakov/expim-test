defmodule Expim.ReceiptSourceTest do
  use Expim.DataCase

  alias Expim.{Analysis, Analyst, Inventory, Receipt, Repo}
  alias Expim.Test.FakeApi

  defp prepare_baseline! do
    Application.put_env(:expim, :analyst_sync, true)
    assert {:ok, %{analysis: analysis}} = Analyst.bootstrap()
    FakeApi.reset()
    analysis
  end

  defp white(snapshot), do: Enum.find(snapshot.products, &(&1.id == "white_musk"))

  test "receipts keep the source and change stock and transit accordingly" do
    for {qty, source, stock, transit, deficit, risk, first} <- [
          {100, "extra", 220, 600, 410, 143_500, "27.12"},
          {100, "order", 220, 500, 410, 143_500, "27.12"},
          {600, "extra", 720, 600, 0, 0, nil},
          {600, "order", 720, 0, 0, 0, nil}
        ] do
      prepare_baseline!()

      assert {:ok, %{receipt: receipt, analysis: analysis}} =
               Inventory.create_receipt("white_musk", qty, Ecto.UUID.generate(), source)

      assert receipt.source == source
      assert analysis.status == "ready"

      product = white(Inventory.snapshot())

      assert {product.stock, product.transit, product.selected.deficit, product.selected.risk,
              product.selected.first_shortage} == {stock, transit, deficit, risk, first}

      payload = Analysis.payload(analysis)
      purchases = hd(payload["products"])["purchases"]

      assert purchases["order_size"] == 600
      assert purchases["order_in_transit"] == transit
      assert purchases["received_from_order"] == 600 - transit
      assert purchases["received_extra"] == if(source == "extra", do: qty, else: 0)

      assert {:ok, _} = Inventory.restore_demo()
      restored = white(Inventory.snapshot())
      assert {restored.stock, restored.transit} == {120, 600}
    end
  end

  test "payload carries prices, costs and promotions without journal or secrets" do
    analysis = prepare_baseline!()
    payload = Analysis.payload(analysis)

    for product <- payload["products"] do
      assert Enum.sort(Map.keys(product["pricing"])) ==
               ["fees_and_delivery", "price_today", "purchase_cost", "regular_price"]

      assert is_list(product["sales"]["promos"])

      for key <- ~w(order_size received_from_order order_in_transit) do
        assert is_integer(product["purchases"][key])
      end
    end

    vanilla = Enum.find(payload["products"], &(&1["id"] == "black_vanilla"))
    assert Enum.map(vanilla["sales"]["promos"], & &1["total_units"]) == [45, 38, 32, 60, 100]
    refute Map.has_key?(payload, "receipts")
    refute Jason.encode!(payload) =~ "operation_key"
  end

  test "an order receipt above the remaining transit writes and sends nothing" do
    prepare_baseline!()

    assert {:error, {:over_order, 600}} =
             Inventory.create_receipt("white_musk", 601, "over-1", "order")

    assert Repo.aggregate(Receipt, :count) == 0
    assert FakeApi.count() == 0

    assert {:ok, _} = Inventory.create_receipt("white_musk", 600, "over-2", "order")

    assert {:error, {:over_order, 0}} =
             Inventory.create_receipt("white_musk", 1, "over-3", "order")

    assert {:ok, _} = Inventory.create_receipt("white_musk", 700, "over-4", "extra")
    assert Repo.aggregate(Receipt, :count) == 2
    assert FakeApi.count() == 2
  end

  test "two simultaneous order receipts of the whole batch record only one" do
    prepare_baseline!()

    results =
      ["tab-1", "tab-2"]
      |> Enum.map(fn key ->
        Task.async(fn -> Inventory.create_receipt("white_musk", 600, key, "order") end)
      end)
      |> Enum.map(&Task.await(&1, 10_000))

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &match?({:error, {:over_order, 0}}, &1)) == 1
    assert Repo.aggregate(Receipt, :count) == 1
    assert FakeApi.count() == 1
  end

  test "repeating an accepted order submission returns it without a second record" do
    prepare_baseline!()

    assert {:ok, %{receipt: receipt}} =
             Inventory.create_receipt("white_musk", 600, "again", "order")

    assert {:ok, %{receipt: same, existing: true}} =
             Inventory.create_receipt("white_musk", 600, "again", "order")

    assert same.id == receipt.id
    assert Repo.aggregate(Receipt, :count) == 1
    assert FakeApi.count() == 1
  end

  test "unknown source is refused" do
    assert {:error, :invalid_source} =
             Inventory.create_receipt("white_musk", 10, "bad-source", "gift")

    assert Repo.aggregate(Receipt, :count) == 0
  end

  for {mode, status} <- [{"error", "unavailable"}, {"bad_number", "invalid"}] do
    test "one retry after #{status} sends one request and records no receipt" do
      Application.put_env(:expim, :analyst_sync, true)

      FakeApi.set_mode(%{
        "mode" => unquote(mode),
        "product" => "white_musk,black_vanilla,bergamot"
      })

      assert {:ok, %{analysis: failed}} =
               Inventory.create_receipt("white_musk", 100, "retry-receipt")

      assert failed.status == unquote(status)
      assert Inventory.retryable?(failed)

      FakeApi.reset()

      results =
        1..4
        |> Enum.map(fn _ -> Task.async(fn -> Inventory.retry_analysis(failed.id) end) end)
        |> Enum.map(&Task.await(&1, 10_000))

      assert [{:ok, repeated}] = Enum.filter(results, &match?({:ok, _}, &1))
      assert Enum.count(results, &(&1 == {:error, :not_retryable})) == 3
      assert repeated.status == "ready"
      assert {repeated.kind, repeated.product_id, repeated.qty} == {"receipt", "white_musk", 100}
      assert FakeApi.count() == 1
      assert Repo.aggregate(Receipt, :count) == 1
      assert {:error, :not_retryable} = Inventory.retry_analysis(repeated.id)
    end
  end

  test "retry is refused for old stocks, a pending attempt and a missing key" do
    Application.put_env(:expim, :analyst_sync, true)
    FakeApi.set_mode(%{"mode" => "error"})
    assert {:ok, %{analysis: old}} = Analyst.bootstrap()

    assert {:ok, %{analysis: latest}} = Inventory.create_receipt("white_musk", 100, "newer")
    FakeApi.reset()

    assert {:error, :not_retryable} = Inventory.retry_analysis(old.id)

    Application.put_env(:expim, :api_key, nil)
    assert {:error, :not_retryable} = Inventory.retry_analysis(latest.id)
    Application.put_env(:expim, :api_key, "test-api-key")

    latest
    |> Ecto.Changeset.change(status: "pending", completed_at: nil, error: nil)
    |> Repo.update!()

    assert {:error, :not_retryable} = Inventory.retry_analysis(latest.id)
    assert FakeApi.count() == 0
  end

  test "checking is announced only after the response and before the ready result" do
    Application.put_env(:expim, :analyst_sync, false)
    Application.put_env(:expim, :api_timeout_ms, 3_000)
    on_exit(fn -> Application.put_env(:expim, :api_timeout_ms, 500) end)
    FakeApi.set_mode(%{"mode" => "delay", "delay_ms" => 300})
    Phoenix.PubSub.subscribe(Expim.PubSub, Inventory.topic())

    assert {:ok, %{analysis: %{id: id}}} =
             Inventory.create_receipt("white_musk", 100, "events")

    assert_receive {:inventory_changed}
    assert Repo.get(Analysis, id).status == "pending"
    refute_receive {:analysis_checking, ^id}, 200

    assert_receive {:analysis_checking, ^id}, 2_000
    assert FakeApi.completed() >= 1
    assert_receive {:inventory_changed}, 2_000
    assert Repo.get(Analysis, id).status == "ready"
  end
end
