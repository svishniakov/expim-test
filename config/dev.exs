import Config

config :expim, Expim.Repo,
  database: Path.expand("../priv/expim_dev.db", __DIR__),
  pool_size: 1,
  busy_timeout: 5_000,
  journal_mode: :wal

config :expim, ExpimWeb.Endpoint,
  http: [ip: {0, 0, 0, 0}, port: 4000],
  check_origin: false,
  code_reloader: false,
  debug_errors: true,
  secret_key_base:
    System.get_env("SECRET_KEY_BASE") || Base.encode64(:crypto.strong_rand_bytes(64)),
  watchers: []

config :expim, :bootstrap_on_start, true
config :expim, :migrate_on_start, true
config :expim, :auth_login, System.get_env("EXPIM_LOGIN")
config :expim, :auth_password, System.get_env("EXPIM_PASSWORD")
config :expim, :api_key, System.get_env("EXPIM_API_KEY")
config :expim, :api_base_url, System.get_env("EXPIM_API_BASE_URL") || "https://api.deepseek.com"
config :expim, :api_timeout_ms, 120_000

config :logger, :default_formatter, format: "[$level] $message\n"
config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime
