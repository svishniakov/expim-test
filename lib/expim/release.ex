defmodule Expim.Release do
  @moduledoc false

  @app :expim

  def migrate do
    load_app()

    for repo <- Application.fetch_env!(@app, :ecto_repos) do
      Ecto.Migrator.with_repo(repo, fn repo ->
        Ecto.Migrator.run(repo, Application.app_dir(@app, "priv/repo/migrations"), :up, all: true)
      end)
    end
  end

  defp load_app do
    Application.load(@app)
  end
end
