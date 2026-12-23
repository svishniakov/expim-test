defmodule ExpimWeb.ConnCase do
  use ExUnit.CaseTemplate
  @endpoint ExpimWeb.Endpoint
  import Phoenix.ConnTest

  using do
    quote do
      @endpoint ExpimWeb.Endpoint

      import Plug.Conn
      import Phoenix.ConnTest
      import Phoenix.LiveViewTest
      import ExpimWeb.ConnCase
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
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end

  def authed_conn(conn, token \\ nil) do
    token = token || Ecto.UUID.generate()

    conn
    |> Plug.Test.init_test_session(%{
      "authenticated" => true,
      "session_token" => token,
      "login" => "demo"
    })
  end

  def login_conn(conn) do
    login = Application.get_env(:expim, :auth_login)
    password = Application.get_env(:expim, :auth_password)

    conn
    |> Plug.Conn.put_private(:plug_skip_csrf_protection, true)
    |> post("/login", %{"login" => login, "password" => password})
  end
end
