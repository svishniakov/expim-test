defmodule ExpimWeb.LoginController do
  use Phoenix.Controller, formats: [:html]

  import Plug.Conn

  alias ExpimWeb.Auth

  def root(conn, _params) do
    if Auth.authenticated?(conn) do
      redirect(conn, to: "/summary")
    else
      redirect(conn, to: "/login")
    end
  end

  def new(conn, _params) do
    if Auth.authenticated?(conn) do
      redirect(conn, to: "/summary")
    else
      render_login(conn, nil, "")
    end
  end

  def create(conn, %{"login" => login, "password" => password}) do
    if Auth.valid_credentials?(login, password) do
      token = Auth.new_session_token()

      conn
      |> configure_session(renew: true)
      |> put_session("authenticated", true)
      |> put_session("session_token", token)
      |> put_session("login", login)
      |> put_session("show_onboarding", true)
      |> redirect(to: "/summary")
    else
      render_login(conn, "Проверьте логин и пароль.", login)
    end
  end

  def create(conn, _params) do
    render_login(conn, "Проверьте логин и пароль.", "")
  end

  def delete(conn, _params) do
    token = get_session(conn, "session_token")

    if is_binary(token) do
      Auth.revoke_session(token)
    end

    conn
    |> configure_session(drop: true)
    |> redirect(to: "/login")
  end

  defp render_login(conn, error, login) do
    conn
    |> put_root_layout(false)
    |> put_view(ExpimWeb.LoginHTML)
    |> render(:login, error: error, login: login)
  end
end

defmodule ExpimWeb.LoginHTML do
  use Phoenix.Component

  def login(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="ru">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>EXPIM Control</title>
        <link rel="icon" href="data:," />
        <link rel="stylesheet" href="/assets/css/app.css" />
      </head>
      <body>
        <main class="login">
          <form class="panel" method="post" action="/login">
            <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
            <h1 class="brand">
              <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true">
                <path fill="#ef5b24" d="M5 2h19l-3 5H2zm-2 8h16l-3 4H0zm2 7h17l-3 5H2z" />
              </svg>
              <b>EXPIM</b> Control
            </h1>
            <label class="field">
              <span>Логин</span>
              <input
                class="input"
                name="login"
                autocomplete="username"
                value={@login}
                aria-invalid={@error && "true"}
              />
            </label>
            <label class="field">
              <span>Пароль</span>
              <input
                class="input"
                type="password"
                name="password"
                autocomplete="current-password"
                aria-invalid={@error && "true"}
              />
            </label>
            <div :if={@error} class="field-error" role="alert">{@error}</div>
            <button class="btn primary" type="submit">Войти</button>
          </form>
        </main>
      </body>
    </html>
    """
  end
end
