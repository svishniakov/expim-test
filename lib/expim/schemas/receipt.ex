defmodule Expim.Receipt do
  use Ecto.Schema
  import Ecto.Changeset

  schema "receipts" do
    field :product_id, :string
    field :qty, :integer
    field :operation_key, :string
    field :analysis_id, :string
    field :source, :string, default: "extra"

    timestamps(type: :utc_datetime_usec)
  end

  @sources ~w(extra order)

  def sources, do: @sources

  def changeset(receipt, attrs) do
    receipt
    |> cast(attrs, [:product_id, :qty, :operation_key, :analysis_id, :source])
    |> validate_required([:product_id, :qty, :operation_key, :analysis_id, :source])
    |> validate_inclusion(:source, @sources)
    |> validate_number(:qty, greater_than: 0)
    |> unique_constraint(:operation_key)
  end
end
