defmodule ExpimWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :expim

  @session_options [
    store: :cookie,
    key: "_expim_key",
    signing_salt: "expim-session-signing",
    same_site: "Lax",
    http_only: true
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: [connect_info: [session: @session_options]]

  plug Plug.Static,
    at: "/",
    from: :expim,
    gzip: false,
    only: ~w(assets fonts favicon.ico robots.txt)

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug ExpimWeb.Router
end
