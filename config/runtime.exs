import Config

if System.get_env("PHX_SERVER") do
  config :expim, ExpimWeb.Endpoint, server: true
end

if port = System.get_env("PORT") do
  config :expim, ExpimWeb.Endpoint, http: [port: String.to_integer(port)]
end

if config_env() == :prod do
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise "environment variable SECRET_KEY_BASE is missing"

  database_path = System.get_env("DATABASE_PATH") || "/data/expim.db"
  File.mkdir_p!(Path.dirname(database_path))

  config :expim, Expim.Repo,
    database: database_path,
    pool_size: 1,
    busy_timeout: 5_000,
    journal_mode: :wal

  config :expim, ExpimWeb.Endpoint,
    url: [host: System.get_env("PHX_HOST") || "localhost", port: 80, scheme: "http"],
    http: [ip: {0, 0, 0, 0}],
    secret_key_base: secret_key_base,
    check_origin: false

  config :expim, :auth_login, System.get_env("EXPIM_LOGIN")
  config :expim, :auth_password, System.get_env("EXPIM_PASSWORD")
  config :expim, :api_key, System.get_env("EXPIM_API_KEY")
  config :expim, :api_base_url, System.get_env("EXPIM_API_BASE_URL") || "https://api.deepseek.com"

  config :expim,
         :api_timeout_ms,
         String.to_integer(System.get_env("EXPIM_API_TIMEOUT_MS") || "120000")

  config :expim, :bootstrap_on_start, true
  config :expim, :migrate_on_start, true
  config :expim, :fault_mode, System.get_env("EXPIM_TEST_FAULT")
end
