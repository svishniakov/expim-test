defmodule ExpimWeb.Router do
  use Phoenix.Router

  import Plug.Conn
  import Phoenix.Controller
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ExpimWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :authenticated do
    plug ExpimWeb.AuthPlug
  end

  scope "/", ExpimWeb do
    pipe_through :browser

    get "/", LoginController, :root
    get "/login", LoginController, :new
    post "/login", LoginController, :create
    get "/logout", LoginController, :delete
  end

  scope "/", ExpimWeb do
    pipe_through [:browser, :authenticated]

    get "/guide", GuideController, :show

    live_session :authenticated, on_mount: [ExpimWeb.AuthOnMount] do
      live "/summary", DashboardLive, :summary
      live "/products/:id", DashboardLive, :product
      live "/settings", DashboardLive, :settings
    end
  end
end
