defmodule Expim.Repo.Migrations.AddReceiptSource do
  use Ecto.Migration

  def change do
    alter table(:receipts) do
      add :source, :string, null: false, default: "extra"
    end
  end
end
