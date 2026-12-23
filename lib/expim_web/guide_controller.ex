defmodule ExpimWeb.GuideController do
  use Phoenix.Controller, formats: [:html]

  import Plug.Conn

  def show(conn, _params) do
    path = Application.app_dir(:expim, "priv/guide/index.html")

    conn
    |> put_resp_content_type("text/html", "utf-8")
    |> send_file(200, path)
  end
end
