defmodule Expim.DataCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      alias Expim.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Expim.DataCase
      import Expim.TestHelpers
    end
  end

  setup tags do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Expim.Repo, shared: true)
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
    Expim.Test.FakeApi.reset()
    Application.put_env(:expim, :api_key, "test-api-key")
    Application.put_env(:expim, :fault_mode, nil)
    Application.delete_env(:expim, :demo_products_override)
    Application.put_env(:expim, :analyst_sync, false)
    _ = tags
    :ok
  end
end
