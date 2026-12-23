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
  Performs one completion request. Returns `{:ok, decoded_json}` for a valid
  JSON model payload, `{:error, :invalid}` for empty/truncated/invalid model
  output, `{:error, :unavailable}` for transport/API/timeouts and
  `{:error, :unconfigured}` when no API key is configured.
  """
  def complete(payload) do
    if configured?() do
      timeout = timeout_ms()

      task =
        Task.Supervisor.async_nolink(Expim.TaskSupervisor, fn -> request(payload, timeout) end)

      case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
        {:ok, result} -> result
        {:exit, _reason} -> {:error, :unavailable}
        nil -> {:error, :unavailable}
      end
    else
      {:error, :unconfigured}
    end
  end

  defp request(payload, timeout) do
    base_url =
      (Application.get_env(:expim, :api_base_url) || "https://api.deepseek.com")
      |> to_string()
      |> String.trim_trailing("/")

    url = base_url <> "/chat/completions"
    key = Application.get_env(:expim, :api_key)
    body = Analyst.request_body(payload)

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

        {:ok, %Req.Response{status: _status}} ->
          {:error, :unavailable}

        {:error, _reason} ->
          {:error, :unavailable}
      end
    rescue
      _error -> {:error, :unavailable}
    catch
      _kind, _reason -> {:error, :unavailable}
    end
  end

  defp parse_envelope(raw) when is_binary(raw) do
    if String.trim(raw) == "" do
      {:error, :invalid}
    else
      case Jason.decode(raw) do
        {:ok, decoded} -> parse_envelope(decoded)
        {:error, _} -> {:error, :invalid}
      end
    end
  end

  defp parse_envelope(raw) when is_map(raw) do
    with %{"choices" => [first | _]} <- raw,
         %{"message" => %{"content" => content}} when is_binary(content) <- first do
      if String.trim(content) == "" do
        {:error, :invalid}
      else
        case Jason.decode(content) do
          {:ok, decoded} when is_map(decoded) -> {:ok, decoded}
          {:ok, _other} -> {:error, :invalid}
          {:error, _} -> {:error, :invalid}
        end
      end
    else
      _ -> {:error, :invalid}
    end
  end

  defp parse_envelope(_), do: {:error, :invalid}
end
