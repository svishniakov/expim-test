import Config

database =
  Path.join(
    System.tmp_dir!(),
    "expim_test#{System.get_env("MIX_TEST_PARTITION", "")}.db"
  )

config :expim, Expim.Repo,
  database: database,
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 1,
  busy_timeout: 5_000,
  journal_mode: :wal,
  stacktrace: false,
  show_sensitive_data_on_connection_error: false

config :expim, ExpimWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base:
    System.get_env("SECRET_KEY_BASE") || Base.encode64(:crypto.strong_rand_bytes(64)),
  server: false,
  check_origin: false

config :expim, :bootstrap_on_start, false
config :expim, :migrate_on_start, false
config :expim, :auth_login, System.get_env("EXPIM_TEST_LOGIN") || "demo"

config :expim,
       :auth_password,
       System.get_env("EXPIM_TEST_PASSWORD") ||
         Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)

config :expim, :api_base_url, "http://127.0.0.1:1"
config :expim, :api_key, "test-api-key"
config :expim, :api_timeout_ms, 500

config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
config :phoenix, :stacktrace_depth, 20
