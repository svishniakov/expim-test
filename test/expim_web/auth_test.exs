defmodule ExpimWeb.AuthTest do
  use ExpimWeb.ConnCase

  alias ExpimWeb.Auth

  test "login form is the only page without session", %{conn: conn} do
    conn = get(conn, "/login")
    html = html_response(conn, 200)
    assert html =~ "EXPIM Control"
    assert html =~ "Логин"
    assert html =~ "Пароль"
    assert html =~ "Войти"
    refute html =~ "Демо ·"
  end

  test "wrong password shows error and keeps access closed", %{conn: conn} do
    conn =
      conn
      |> put_private(:plug_skip_csrf_protection, true)
      |> post("/login", %{
        "login" => Application.get_env(:expim, :auth_login),
        "password" => "wrong-password"
      })

    assert html_response(conn, 200) =~ "Проверьте логин и пароль."
    conn = get(recycle(conn), "/summary")
    assert redirected_to(conn) == "/login"
  end

  test "valid credentials open summary with demo mark and cut date", %{conn: conn} do
    conn = login_conn(conn)
    assert redirected_to(conn) == "/summary"

    conn = get(recycle(conn), "/summary")
    html = html_response(conn, 200)
    assert html =~ "Демо · 23 декабря 2026"
    assert html =~ "23 ноября – 22 декабря"
    assert html =~ "Сводка"
  end

  test "protected addresses redirect to login without session", %{conn: conn} do
    for path <- ["/summary", "/products/white_musk", "/products/black_vanilla", "/settings"] do
      redirected = get(conn, path)
      assert redirected_to(redirected) == "/login"
    end
  end

  test "root redirects according to session" do
    assert redirected_to(get(build_conn(), "/")) == "/login"
    assert redirected_to(get(authed_conn(build_conn()), "/")) == "/summary"
  end

  test "live view without session redirects to login" do
    assert {:error, {:redirect, %{to: "/login"}}} = live(build_conn(), "/summary")
    assert {:error, {:redirect, %{to: "/login"}}} = live(build_conn(), "/products/white_musk")
  end

  test "logout clears session and closes tabs of that session" do
    token = Ecto.UUID.generate()
    conn = authed_conn(build_conn(), token)
    assert {:ok, view, _html} = live(conn, "/summary")

    Auth.close_session(token)
    assert_redirect(view, "/logout")

    conn = get(recycle(conn), "/logout")
    assert redirected_to(conn) == "/login"
    assert redirected_to(get(recycle(conn), "/summary")) == "/login"
  end

  test "logout button navigates to logout and clears session" do
    token = Ecto.UUID.generate()
    old_conn = authed_conn(build_conn(), token)
    conn = authed_conn(build_conn(), token)
    assert {:ok, view, _html} = live(conn, "/summary")

    assert {:error, {:redirect, %{to: "/logout"}}} = render_click(view, "logout")

    conn = get(recycle(conn), "/logout")
    assert redirected_to(conn) == "/login"
    assert redirected_to(get(old_conn, "/summary")) == "/login"
  end

  test "old session cookie cannot be replayed after logout" do
    token = Ecto.UUID.generate()
    old_conn = authed_conn(build_conn(), token)
    logout_conn = get(authed_conn(build_conn(), token), "/logout")
    assert redirected_to(logout_conn) == "/login"

    assert redirected_to(get(old_conn, "/summary")) == "/login"
    assert redirected_to(get(old_conn, "/products/white_musk")) == "/login"
    assert redirected_to(get(old_conn, "/settings")) == "/login"
    assert {:error, {:redirect, %{to: "/login"}}} = live(old_conn, "/summary")
  end
end
