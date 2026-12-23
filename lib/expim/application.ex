defmodule Expim.Application do
  @moduledoc false

  use Application
  require Logger

  @impl true
  def start(_type, _args) do
    children = [
      Expim.Repo,
      Expim.Migrator,
      {Phoenix.PubSub, name: Expim.PubSub},
      {ExpimWeb.SessionRevocations, []},
      {Task.Supervisor, name: Expim.TaskSupervisor},
      ExpimWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: Expim.Supervisor]

    with {:ok, pid} <- Supervisor.start_link(children, opts) do
      maybe_bootstrap()
      {:ok, pid}
    end
  end

  @impl true
  def config_change(changed, _new, removed) do
    ExpimWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp maybe_bootstrap do
    if Application.get_env(:expim, :bootstrap_on_start, true) do
      try do
        Expim.Analyst.bootstrap()
      rescue
        error ->
          Logger.warning("Analyst bootstrap skipped: #{Exception.message(error)}")
      end
    end
  end
end
