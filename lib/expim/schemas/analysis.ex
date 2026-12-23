defmodule Expim.Analysis do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :string, autogenerate: false}
  schema "analyses" do
    field :kind, :string
    field :state_key, :string
    field :receipt_id, :integer
    field :product_id, :string
    field :qty, :integer
    field :stocks_json, :string
    field :payload_json, :string
    field :result_json, :string
    field :status, :string
    field :error, :string
    field :requested_at, :utc_datetime_usec
    field :completed_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(analysis, attrs) do
    analysis
    |> cast(attrs, [
      :id,
      :kind,
      :state_key,
      :receipt_id,
      :product_id,
      :qty,
      :stocks_json,
      :payload_json,
      :result_json,
      :status,
      :error,
      :requested_at,
      :completed_at
    ])
    |> validate_required([
      :id,
      :kind,
      :state_key,
      :stocks_json,
      :payload_json,
      :status,
      :requested_at
    ])
  end

  def payload(%__MODULE__{payload_json: json}) when is_binary(json), do: Jason.decode!(json)
  def stocks(%__MODULE__{stocks_json: json}) when is_binary(json), do: Jason.decode!(json)

  def result(%__MODULE__{result_json: json}) when is_binary(json) and json != "",
    do: Jason.decode!(json)

  def result(_), do: nil

  def accepted(%__MODULE__{} = analysis) do
    case result(analysis) do
      %{} = result -> Map.new(result, &with_accepted_at(&1, analysis.completed_at))
      _ -> %{}
    end
  end

  def accepted(nil), do: %{}

  defp with_accepted_at({id, %{} = entry}, %DateTime{} = completed_at),
    do: {id, Map.put_new(entry, "accepted_at", DateTime.to_iso8601(completed_at))}

  defp with_accepted_at(entry, _completed_at), do: entry
end
