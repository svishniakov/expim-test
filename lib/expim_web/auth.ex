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
    if session["authenticated"] == true and is_binary(session["session_token"]) do
      {:cont, assign(socket, :session_token, session["session_token"])}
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
      is_binary(get_session(conn, "session_token"))
  end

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
end
