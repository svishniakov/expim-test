defmodule ExpimWeb.SessionRevocations do
  @moduledoc false

  use Agent

  def start_link(_opts \\ []) do
    Agent.start_link(
      fn -> %{revoked: MapSet.new(), onboarding_dismissed: MapSet.new()} end,
      name: __MODULE__
    )
  end

  def revoke(token) when is_binary(token) do
    case Process.whereis(__MODULE__) do
      nil ->
        :ok

      _pid ->
        Agent.update(__MODULE__, &Map.update!(&1, :revoked, fn s -> MapSet.put(s, token) end))
    end
  end

  def revoked?(token) when is_binary(token) do
    case Process.whereis(__MODULE__) do
      nil -> false
      _pid -> Agent.get(__MODULE__, &MapSet.member?(&1.revoked, token))
    end
  end

  def dismiss_onboarding(token) when is_binary(token) do
    case Process.whereis(__MODULE__) do
      nil ->
        :ok

      _pid ->
        Agent.update(
          __MODULE__,
          &Map.update!(&1, :onboarding_dismissed, fn s -> MapSet.put(s, token) end)
        )
    end
  end

  def onboarding_dismissed?(token) when is_binary(token) do
    case Process.whereis(__MODULE__) do
      nil -> false
      _pid -> Agent.get(__MODULE__, &MapSet.member?(&1.onboarding_dismissed, token))
    end
  end
end

defmodule ExpimWeb.AuthPlug do
  @moduledoc false

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    if ExpimWeb.Auth.authenticated?(conn) do
      conn
    else
      conn
      |> Phoenix.Controller.redirect(to: "/login")
      |> halt()
    end
  end
end

defmodule ExpimWeb.AuthOnMount do
  @moduledoc false

  import Phoenix.LiveView
  import Phoenix.Component

  def on_mount(:default, _params, session, socket) do
    token = session["session_token"]

    if session["authenticated"] == true and ExpimWeb.Auth.session_valid?(token) do
      {:cont, assign(socket, :session_token, token)}
    else
      {:halt, redirect(socket, to: "/login")}
    end
  end
end

defmodule ExpimWeb.Auth do
  @moduledoc false

  import Plug.Conn

  def authenticated?(conn) do
    get_session(conn, "authenticated") == true and
      session_valid?(get_session(conn, "session_token"))
  end

  def session_valid?(token) when is_binary(token) do
    not ExpimWeb.SessionRevocations.revoked?(token)
  end

  def session_valid?(_), do: false

  def valid_credentials?(login, password) do
    expected_login = Application.get_env(:expim, :auth_login)
    expected_password = Application.get_env(:expim, :auth_password)

    is_binary(expected_login) and is_binary(expected_password) and
      expected_login != "" and expected_password != "" and
      Plug.Crypto.secure_compare(to_string(login), expected_login) and
      Plug.Crypto.secure_compare(to_string(password), expected_password)
  end

  def new_session_token, do: Ecto.UUID.generate()

  def session_topic(token) when is_binary(token), do: "expim:session:" <> token

  def subscribe_session(token) when is_binary(token) do
    Phoenix.PubSub.subscribe(Expim.PubSub, session_topic(token))
  end

  def close_session(token) when is_binary(token) do
    Phoenix.PubSub.broadcast(Expim.PubSub, session_topic(token), {:session_closed, token})
  end

  def revoke_session(token) when is_binary(token) do
    ExpimWeb.SessionRevocations.revoke(token)
    close_session(token)
  end

  def dismiss_onboarding(token) when is_binary(token) do
    ExpimWeb.SessionRevocations.dismiss_onboarding(token)
  end

  def dismiss_onboarding(_), do: :ok

  def onboarding_dismissed?(token) when is_binary(token) do
    ExpimWeb.SessionRevocations.onboarding_dismissed?(token)
  end

  def onboarding_dismissed?(_), do: false
end
