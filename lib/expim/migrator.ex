defmodule Expim.Migrator do
  @moduledoc false

  def child_spec(_opts) do
    %{
      id: __MODULE__,
      start: {__MODULE__, :start_link, []},
      restart: :temporary,
      type: :worker
    }
  end

  def start_link do
    if Application.get_env(:expim, :migrate_on_start, true) do
      path = Application.app_dir(:expim, "priv/repo/migrations")
      Ecto.Migrator.run(Expim.Repo, path, :up, all: true, log: false)
    end

    :ignore
  end
end
