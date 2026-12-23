import Config

config :expim,
  ecto_repos: [Expim.Repo],
  generators: [timestamp_type: :utc_datetime_usec]

config :expim, Expim.Repo,
  database: Path.expand("../priv/expim_dev.db", __DIR__),
  pool_size: 1,
  busy_timeout: 5_000,
  journal_mode: :wal,
  stacktrace: true,
  show_sensitive_data_on_connection_error: true

config :expim, ExpimWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: ExpimWeb.ErrorHTML],
    layout: false
  ],
  pubsub_server: Expim.PubSub,
  live_view: [signing_salt: "expim-control-live-view"],
  check_origin: false

config :phoenix, :json_library, Jason

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

import_config "#{config_env()}.exs"
