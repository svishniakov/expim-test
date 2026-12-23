defmodule Expim.UpgradeTest do
  use ExUnit.Case, async: false

  alias Expim.{Analyst, Inventory, Repo}
  alias Expim.Test.FakeApi

  @previous_version 20_261_223_000_001

  setup do
    database =
      Path.join(System.tmp_dir!(), "expim_upgrade_#{System.unique_integer([:positive])}.db")

    {:ok, pid} =
      Repo.start_link(
        name: nil,
        database: database,
        pool: DBConnection.ConnectionPool,
        pool_size: 1,
        log: false
      )

    previous = Repo.put_dynamic_repo(pid)
    FakeApi.reset()
    Application.put_env(:expim, :api_key, "test-api-key")
    Application.put_env(:expim, :fault_mode, nil)
    Application.put_env(:expim, :analyst_sync, true)

    on_exit(fn ->
      Application.put_env(:expim, :analyst_sync, false)
      Enum.each(["", "-wal", "-shm"], &File.rm(database <> &1))
    end)

    %{pid: pid, previous: previous}
  end

  defp migrate(pid, opts) do
    path = Application.app_dir(:expim, "priv/repo/migrations")
    Ecto.Migrator.run(Repo, path, :up, Keyword.merge(opts, dynamic_repo: pid, log: false))
  end

  defp insert_old_receipt(product_id, qty, key) do
    Repo.query!(
      """
      INSERT INTO receipts (product_id, qty, operation_key, analysis_id, inserted_at, updated_at)
      VALUES (?1, ?2, ?3, ?4, ?5, ?5)
      """,
      [product_id, qty, key, "old-" <> key, "2026-12-23T08:00:00.000000Z"]
    )

    Repo.query!(
      """
      INSERT INTO analyses (id, kind, state_key, product_id, qty, stocks_json, payload_json,
        result_json, status, requested_at, completed_at, inserted_at, updated_at)
      VALUES (?1, 'receipt', ?2, ?3, ?4, '{}', '{}', ?5, 'ready', ?6, ?6, ?6, ?6)
      """,
      [
        "old-" <> key,
        "previous-version-" <> key,
        product_id,
        qty,
        Jason.encode!(%{product_id => %{"basis" => "СТАРЫЙ СОВЕТ"}}),
        "2026-12-23T08:00:00.000000Z"
      ]
    )
  end

  test "a database of the previous version keeps its receipts as extra batches", context do
    migrate(context.pid, to: @previous_version)
    insert_old_receipt("white_musk", 100, "white-100")
    insert_old_receipt("black_vanilla", 50, "vanilla-50")

    migrate(context.pid, all: true)

    snapshot = Inventory.snapshot()
    white = Enum.find(snapshot.products, &(&1.id == "white_musk"))
    vanilla = Enum.find(snapshot.products, &(&1.id == "black_vanilla"))

    assert Enum.map(snapshot.receipts, &{&1.product_id, &1.qty, &1.source}) ==
             [{"black_vanilla", 50, "extra"}, {"white_musk", 100, "extra"}]

    assert {white.stock, white.transit} == {220, 600}
    assert vanilla.stock == 375

    for product <- snapshot.products do
      assert Inventory.result_for(snapshot, product.id) == nil
    end

    assert {:ok, %{created: true, analysis: analysis}} = Analyst.bootstrap()
    assert analysis.status == "ready"
    assert FakeApi.count() == 1

    assert {:ok, %{created: false}} = Analyst.bootstrap()
    assert FakeApi.count() == 1

    Repo.put_dynamic_repo(context.previous)
  end
end
