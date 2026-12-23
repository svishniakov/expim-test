defmodule Expim.Analyst do
  @moduledoc false

  alias Expim.{Analysis, Clock, DemoData, Repo}
  alias Expim.Analyst.{Client, Prompt, Validator}

  import Ecto.Query
  require Logger

  @stages ~w(http response structure validation forecast config internal)a
  @codes ~w(http_status transport_error task_exit timeout client_exception empty_body whitespace_body invalid_envelope_json invalid_envelope finish_length unexpected_finish_reason invalid_content empty_content whitespace_content truncated_json invalid_json non_object_json invalid_response invalid_products product_count product_id duplicate_product invalid_product_entry missing_field invalid_field_type empty_field field_mismatch bad_number bad_date other_scenario_fact bad_action missing_deficit_mention missing_shortage_date repeats_risk unexpected_comment order_complete exception no_key)a
  @fields ~w(response products verdict action_kind deficit leftover risk expedite_qty first_shortage basis action changes summary_comment)a
  @finish_reasons ~w(stop length content_filter tool_calls insufficient_system_resource unknown other)a

  def system_prompt, do: Prompt.system_prompt()

  def user_message(payload), do: Prompt.user_message(payload)

  def request_body(payload) do
    %{
      "model" => "deepseek-flash",
      "messages" => [
        %{"role" => "system", "content" => system_prompt()},
        %{"role" => "user", "content" => user_message(payload)}
      ],
      "response_format" => %{"type" => "json_object"},
      "stream" => false,
      "reasoning_effort" => "low",
      "max_tokens" => 8192
    }
  end

  def configured?, do: Client.configured?()

  def bootstrap do
    Expim.Inventory.bootstrap()
  end

  def enqueue(analysis_id) do
    if Application.get_env(:expim, :analyst_sync, false) do
      run(analysis_id)
    else
      Task.Supervisor.start_child(Expim.TaskSupervisor, fn -> run(analysis_id) end)
    end
  end

  def run(analysis_id) do
    try do
      case Repo.get(Analysis, analysis_id) do
        %Analysis{status: "pending"} = analysis ->
          execute(analysis)

        _ ->
          :ok
      end
    rescue
      _error ->
        fail(analysis_id, "unavailable", %{stage: :internal, code: :exception})
        :ok
    catch
      _kind, _reason ->
        fail(analysis_id, "unavailable", %{stage: :internal, code: :exception})
        :ok
    end
  end

  defp execute(analysis) do
    if configured?() do
      payload = Analysis.payload(analysis)

      case Client.complete(payload) do
        {:ok, response, meta} ->
          Expim.Inventory.broadcast_checking(analysis.id)

          case Validator.validate_detailed(response, payload) do
            {:ok, result} ->
              finish(analysis.id, "ready", nil, result)

            {:error, detail} ->
              fail(analysis.id, "invalid", validation_diagnostic(detail, meta))
          end

        {:error, diagnostic} ->
          fail(analysis.id, failure_status(diagnostic), diagnostic)
      end
    else
      fail(
        analysis.id,
        "unconfigured",
        %{stage: :config, code: :no_key}
      )
    end
  end

  defp failure_status(%{stage: :config, code: :no_key}), do: "unconfigured"
  defp failure_status(%{stage: :http}), do: "unavailable"
  defp failure_status(%{stage: :response}), do: "invalid"

  defp failure_status(%{stage: stage}) when stage in [:structure, :validation, :forecast],
    do: "invalid"

  defp failure_status(_diagnostic), do: "unavailable"

  defp validation_diagnostic(detail, meta) do
    detail
    |> Map.take([:stage, :code, :product_id, :field])
    |> Map.merge(
      Map.take(meta, [:finish_reason, :prompt_tokens, :completion_tokens, :total_tokens])
    )
    |> Map.update(:product_id, nil, &safe_product_id/1)
  end

  defp fail(analysis_id, status, diagnostic) do
    error = format_diagnostic(diagnostic)
    Logger.warning("analyst_failure #{error}")
    finish(analysis_id, status, error, nil)
  end

  defp format_diagnostic(diagnostic) do
    [
      "stage=#{safe_atom(diagnostic[:stage], @stages)}",
      "code=#{safe_atom(diagnostic[:code], @codes)}"
    ]
    |> append_integer("http_status", diagnostic[:http_status])
    |> append_atom("finish_reason", diagnostic[:finish_reason], @finish_reasons)
    |> append_integer("prompt_tokens", diagnostic[:prompt_tokens])
    |> append_integer("completion_tokens", diagnostic[:completion_tokens])
    |> append_integer("total_tokens", diagnostic[:total_tokens])
    |> append_product(diagnostic[:product_id])
    |> append_field(diagnostic[:field])
    |> Enum.join(" ")
  end

  defp append_integer(parts, _name, value) when not is_integer(value), do: parts
  defp append_integer(parts, _name, value) when value < 0, do: parts
  defp append_integer(parts, name, value), do: parts ++ ["#{name}=#{value}"]

  defp append_atom(parts, _name, nil, _allowed), do: parts

  defp append_atom(parts, name, value, allowed) when is_atom(value) do
    if value in allowed do
      parts ++ ["#{name}=#{Atom.to_string(value)}"]
    else
      parts ++ ["#{name}=unknown"]
    end
  end

  defp append_atom(parts, name, _value, _allowed), do: parts ++ ["#{name}=unknown"]

  defp append_product(parts, product_id) when is_binary(product_id) do
    if product_id in DemoData.product_ids() do
      parts ++ ["product_id=#{product_id}"]
    else
      parts
    end
  end

  defp append_product(parts, _product_id), do: parts

  defp append_field(parts, field) when is_atom(field) do
    if field in @fields do
      parts ++ ["field=#{Atom.to_string(field)}"]
    else
      parts
    end
  end

  defp append_field(parts, _field), do: parts

  defp safe_atom(value, allowed) when is_atom(value) do
    if value in allowed, do: Atom.to_string(value), else: "unknown"
  end

  defp safe_atom(_value, _allowed), do: "unknown"

  defp safe_product_id(product_id) when is_binary(product_id) do
    if product_id in DemoData.product_ids(), do: product_id, else: nil
  end

  defp safe_product_id(_product_id), do: nil

  def finish(analysis_id, status, error, result) do
    count =
      case Repo.transaction(fn ->
             now = Clock.now()

             updates =
               [status: status, completed_at: now, error: error]
               |> maybe_put_result(result)

             {count, _} =
               Repo.update_all(
                 from(a in Analysis, where: a.id == ^analysis_id and a.status == "pending"),
                 set: updates
               )

             count
           end) do
        {:ok, count} -> count
        _ -> 0
      end

    if count > 0 do
      Expim.Inventory.broadcast_change()
    end

    :ok
  end

  defp maybe_put_result(updates, nil), do: updates

  defp maybe_put_result(updates, result) do
    Keyword.put(updates, :result_json, Jason.encode!(result))
  end
end
