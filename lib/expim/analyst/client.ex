defmodule Expim.Analyst.Client do
  @moduledoc false

  alias Expim.Analyst

  @default_timeout_ms 120_000

  def timeout_ms do
    Application.get_env(:expim, :api_timeout_ms, @default_timeout_ms)
  end

  def configured? do
    case Application.get_env(:expim, :api_key) do
      key when is_binary(key) -> String.trim(key) != ""
      _ -> false
    end
  end

  @doc """
  Performs one completion request for the given products.

  Returns `{:ok, decoded_json, meta}` for a valid JSON model payload, or
  `{:error, diagnostic}` with a fixed stage/code and only safe numbers/atoms.
  """
  def complete(payload, ids) do
    if configured?() do
      timeout = timeout_ms()

      task =
        Task.Supervisor.async_nolink(Expim.TaskSupervisor, fn ->
          request(payload, ids, timeout)
        end)

      case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
        {:ok, result} -> result
        {:exit, _reason} -> {:error, http_error(:task_exit)}
        nil -> {:error, http_error(:timeout)}
      end
    else
      {:error, %{stage: :config, code: :no_key}}
    end
  end

  defp request(payload, ids, timeout) do
    base_url =
      (Application.get_env(:expim, :api_base_url) || "https://api.deepseek.com")
      |> to_string()
      |> String.trim_trailing("/")

    url = base_url <> "/chat/completions"
    key = Application.get_env(:expim, :api_key)
    body = Analyst.request_body(payload, ids)

    headers = [
      {"authorization", "Bearer " <> key},
      {"content-type", "application/json"}
    ]

    try do
      case Req.post(url,
             json: body,
             headers: headers,
             receive_timeout: timeout,
             retry: false,
             decode_body: false
           ) do
        {:ok, %Req.Response{status: 200, body: raw}} ->
          parse_envelope(raw)

        {:ok, %Req.Response{status: status}} when is_integer(status) ->
          {:error, %{stage: :http, code: :http_status, http_status: status}}

        {:ok, _response} ->
          {:error, http_error(:transport_error)}

        {:error, _reason} ->
          {:error, http_error(:transport_error)}
      end
    rescue
      _error -> {:error, http_error(:client_exception)}
    catch
      _kind, _reason -> {:error, http_error(:client_exception)}
    end
  end

  defp parse_envelope(raw) when is_binary(raw) do
    cond do
      raw == "" ->
        {:error, response_error(:empty_body)}

      String.trim(raw) == "" ->
        {:error, response_error(:whitespace_body)}

      true ->
        case Jason.decode(raw) do
          {:ok, decoded} -> parse_envelope(decoded)
          {:error, _} -> {:error, response_error(:invalid_envelope_json)}
        end
    end
  end

  defp parse_envelope(raw) when is_map(raw) do
    case Map.get(raw, "choices") do
      [first | _] when is_map(first) ->
        meta = response_meta(first, raw)
        parse_choice(first, meta)

      _ ->
        {:error, response_error(:invalid_envelope)}
    end
  end

  defp parse_envelope(_), do: {:error, response_error(:invalid_envelope)}

  defp parse_choice(choice, meta) do
    finish_reason = meta.finish_reason

    cond do
      finish_reason == :length ->
        {:error, response_error(:finish_length, meta)}

      finish_reason not in [:stop, :unknown] ->
        {:error, response_error(:unexpected_finish_reason, meta)}

      true ->
        parse_content(choice, meta)
    end
  end

  defp parse_content(choice, meta) do
    message = Map.get(choice, "message")

    if is_map(message) and is_binary(Map.get(message, "content")) do
      content = message["content"]

      cond do
        content == "" ->
          {:error, response_error(:empty_content, meta)}

        String.trim(content) == "" ->
          {:error, response_error(:whitespace_content, meta)}

        true ->
          decode_content(content, meta)
      end
    else
      {:error, response_error(:invalid_content, meta)}
    end
  end

  defp decode_content(content, meta) do
    case Jason.decode(content) do
      {:ok, decoded} when is_map(decoded) ->
        {:ok, decoded, meta}

      {:ok, _other} ->
        {:error, response_error(:non_object_json, meta)}

      {:error, _reason} ->
        code = if truncated_json?(content), do: :truncated_json, else: :invalid_json
        {:error, response_error(code, meta)}
    end
  end

  defp truncated_json?(content) do
    trimmed = String.trim(content)
    last = String.last(trimmed)
    last not in ["}", "]"]
  end

  defp response_meta(choice, envelope) do
    usage = Map.get(envelope, "usage")

    %{
      finish_reason: normalize_finish_reason(Map.get(choice, "finish_reason")),
      prompt_tokens: safe_token_count(usage, "prompt_tokens"),
      completion_tokens: safe_token_count(usage, "completion_tokens"),
      total_tokens: safe_token_count(usage, "total_tokens")
    }
  end

  defp normalize_finish_reason("stop"), do: :stop
  defp normalize_finish_reason("length"), do: :length
  defp normalize_finish_reason("content_filter"), do: :content_filter
  defp normalize_finish_reason("tool_calls"), do: :tool_calls
  defp normalize_finish_reason("insufficient_system_resource"), do: :insufficient_system_resource
  defp normalize_finish_reason(nil), do: :unknown
  defp normalize_finish_reason(_), do: :other

  defp safe_token_count(usage, key) when is_map(usage) do
    case Map.get(usage, key) do
      value when is_integer(value) and value >= 0 -> value
      _ -> nil
    end
  end

  defp safe_token_count(_usage, _key), do: nil

  defp response_error(code, meta \\ %{}) do
    base = %{stage: :response, code: code}

    meta
    |> Map.take([:finish_reason, :prompt_tokens, :completion_tokens, :total_tokens])
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Enum.reduce(base, fn {key, value}, acc -> Map.put(acc, key, value) end)
  end

  defp http_error(code), do: %{stage: :http, code: code}
end
