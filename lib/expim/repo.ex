defmodule Expim.Repo do
  use Ecto.Repo,
    otp_app: :expim,
    adapter: Ecto.Adapters.SQLite3
end
