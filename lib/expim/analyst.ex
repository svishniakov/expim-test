defmodule Expim.Analyst do
  @moduledoc false

  alias Expim.{Analysis, Clock, Repo}
  alias Expim.Analyst.{Client, Prompt, Validator}

  import Ecto.Query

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
      "max_tokens" => 4096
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
        finish(analysis_id, "unavailable", "exception", nil)
        :ok
    catch
      _kind, _reason ->
        finish(analysis_id, "unavailable", "exception", nil)
        :ok
    end
  end

  defp execute(analysis) do
    if configured?() do
      payload = Analysis.payload(analysis)

      case Client.complete(payload) do
        {:ok, response} ->
          case Validator.validate(response, payload) do
            {:ok, result} -> finish(analysis.id, "ready", nil, result)
            {:error, _reason} -> finish(analysis.id, "invalid", "invalid_response", nil)
          end

        {:error, :invalid} ->
          finish(analysis.id, "invalid", "invalid_response", nil)

        {:error, :unavailable} ->
          finish(analysis.id, "unavailable", "unavailable", nil)

        {:error, :unconfigured} ->
          finish(analysis.id, "unconfigured", "no_key", nil)
      end
    else
      finish(analysis.id, "unconfigured", "no_key", nil)
    end
  end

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
