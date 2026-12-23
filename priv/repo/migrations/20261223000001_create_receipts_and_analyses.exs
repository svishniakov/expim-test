defmodule Expim.Repo.Migrations.CreateReceiptsAndAnalyses do
  use Ecto.Migration

  def change do
    create table(:receipts) do
      add :product_id, :string, null: false
      add :qty, :integer, null: false
      add :operation_key, :string, null: false
      add :analysis_id, :string, null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:receipts, [:operation_key])

    create table(:analyses, primary_key: false) do
      add :id, :string, primary_key: true
      add :kind, :string, null: false
      add :state_key, :string, null: false
      add :receipt_id, :integer
      add :product_id, :string
      add :qty, :integer
      add :stocks_json, :text, null: false
      add :payload_json, :text, null: false
      add :result_json, :text
      add :status, :string, null: false
      add :error, :string
      add :requested_at, :utc_datetime_usec, null: false
      add :completed_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create index(:analyses, [:state_key])
    create index(:analyses, [:status])
    create index(:analyses, [:kind])
  end
end
