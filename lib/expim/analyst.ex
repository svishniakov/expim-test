defmodule Expim.Analyst do
  @moduledoc false

  alias Expim.{Analysis, Clock, DemoData, Repo}
  alias Expim.Analyst.{Client, Prompt, Validator}

  import Ecto.Query
  require Logger

  @stages ~w(http response structure validation forecast config internal)a
  @codes ~w(http_status transport_error task_exit timeout client_exception empty_body whitespace_body invalid_envelope_json invalid_envelope finish_length unexpected_finish_reason invalid_content empty_content whitespace_content truncated_json invalid_json non_object_json invalid_response invalid_products missing_product duplicate_product missing_field invalid_field_type empty_field field_mismatch number_in_text order_advice exception interrupted no_key)a
  @fields ~w(response products verdict action_kind basis action changes summary_comment)a
  @finish_reasons ~w(stop length content_filter tool_calls insufficient_system_resource unknown other)a
  @usage_keys [:finish_reason, :prompt_tokens, :completion_tokens, :total_tokens]

  def system_prompt, do: Prompt.system_prompt()

  def request_body(payload, ids \\ DemoData.product_ids()) do
    %{
      "model" => "deepseek-flash",
      "messages" => [
        %{"role" => "system", "content" => system_prompt()},
        %{"role" => "user", "content" => Prompt.user_message(payload, ids)}
      ],
      "response_format" => %{"type" => "json_object"},
      "stream" => false,
      "thinking" => %{"type" => "disabled"},
      "max_tokens" => 2048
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

  def interrupted_error(duration_ms) do
    error =
      format_diagnostic(%{stage: :internal, code: :interrupted, duration_ms: duration_ms})

    Logger.warning("analyst_failure #{error}")
    error
  end

  def run(analysis_id) do
    started = System.monotonic_time(:millisecond)

    try do
      case Repo.get(Analysis, analysis_id) do
        %Analysis{status: "pending"} = analysis ->
          execute(analysis, started)

        _ ->
          :ok
      end
    rescue
      _error ->
        fail(analysis_id, "unavailable", %{stage: :internal, code: :exception}, started)
        :ok
    catch
      _kind, _reason ->
        fail(analysis_id, "unavailable", %{stage: :internal, code: :exception}, started)
        :ok
    end
  end

  defp execute(analysis, started) do
    if configured?() do
      payload = Analysis.payload(analysis)
      accepted = Analysis.accepted(analysis)

      missing =
        payload["products"]
        |> Enum.map(& &1["id"])
        |> Enum.reject(&Map.has_key?(accepted, &1))

      case Client.complete(payload, missing) do
        {:ok, response, meta} ->
          Expim.Inventory.broadcast_checking(analysis.id)

          case Validator.validate(response, payload, missing) do
            {:ok, fresh, rejected} ->
              conclude(analysis.id, Map.merge(fresh, accepted), rejected, meta, started)

            {:error, detail} ->
              fail(
                analysis.id,
                "invalid",
                Map.merge(detail, Map.take(meta, @usage_keys)),
                started
              )
          end

        {:error, diagnostic} ->
          fail(analysis.id, failure_status(diagnostic), diagnostic, started)
      end
    else
      fail(analysis.id, "unconfigured", %{stage: :config, code: :no_key}, started)
    end
  end

  defp conclude(analysis_id, result, [], meta, started) do
    parts =
      []
      |> append_usage(meta)
      |> append_integer("duration_ms", elapsed(started))

    Logger.info("analyst_attempt #{Enum.join(parts, " ")}")
    finish(analysis_id, "ready", nil, result)
  end

  defp conclude(analysis_id, result, rejected, meta, started) do
    usage = Map.put(Map.take(meta, @usage_keys), :duration_ms, elapsed(started))
    errors = Enum.map(rejected, &format_diagnostic(Map.merge(&1, usage)))
    Enum.each(errors, &Logger.warning("analyst_failure #{&1}"))

    result = if result == %{}, do: nil, else: result
    finish(analysis_id, "invalid", Enum.join(errors, "\n"), result)
  end

  defp failure_status(%{stage: :config, code: :no_key}), do: "unconfigured"
  defp failure_status(%{stage: :http}), do: "unavailable"
  defp failure_status(%{stage: :response}), do: "invalid"

  defp failure_status(%{stage: stage}) when stage in [:structure, :validation, :forecast],
    do: "invalid"

  defp failure_status(_diagnostic), do: "unavailable"

  defp fail(analysis_id, status, diagnostic, started) do
    error = format_diagnostic(Map.put(diagnostic, :duration_ms, elapsed(started)))
    Logger.warning("analyst_failure #{error}")
    finish(analysis_id, status, error, nil)
  end

  defp elapsed(started), do: System.monotonic_time(:millisecond) - started

  defp format_diagnostic(diagnostic) do
    [
      "stage=#{safe_atom(diagnostic[:stage], @stages)}",
      "code=#{safe_atom(diagnostic[:code], @codes)}"
    ]
    |> append_integer("http_status", diagnostic[:http_status])
    |> append_usage(diagnostic)
    |> append_product(diagnostic[:product_id])
    |> append_field(diagnostic[:field])
    |> append_integer("duration_ms", diagnostic[:duration_ms])
    |> Enum.join(" ")
  end

  defp append_usage(parts, diagnostic) do
    parts
    |> append_atom("finish_reason", diagnostic[:finish_reason], @finish_reasons)
    |> append_integer("prompt_tokens", diagnostic[:prompt_tokens])
    |> append_integer("completion_tokens", diagnostic[:completion_tokens])
    |> append_integer("total_tokens", diagnostic[:total_tokens])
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

  def finish(analysis_id, status, error, result) do
    count =
      case Repo.transaction(fn ->
             now = Clock.now()

             updates =
               [status: status, completed_at: now, error: error]
               |> maybe_put_result(result, now)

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

  defp maybe_put_result(updates, nil, _now), do: updates

  defp maybe_put_result(updates, result, now) do
    stamped =
      Map.new(result, fn
        {id, %{} = entry} -> {id, Map.put_new(entry, "accepted_at", DateTime.to_iso8601(now))}
        other -> other
      end)

    Keyword.put(updates, :result_json, Jason.encode!(stamped))
  end
end
