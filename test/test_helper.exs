ExUnit.start()

port = Expim.Test.FakeApiServer.free_port()
{:ok, _pid} = Expim.Test.FakeApiServer.start(port)
Application.put_env(:expim, :api_base_url, "http://127.0.0.1:#{port}")

Ecto.Adapters.SQL.Sandbox.mode(Expim.Repo, :manual)
