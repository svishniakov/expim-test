defmodule Expim.Test.FakeApiServer do
  @moduledoc false

  def start(port, ip \\ {127, 0, 0, 1}) do
    Application.ensure_all_started(:bandit)
    Expim.Test.FakeApi.ensure_started()
    Bandit.start_link(plug: Expim.Test.FakeApi.Router, port: port, ip: ip)
  end

  def free_port do
    {:ok, socket} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(socket)
    :gen_tcp.close(socket)
    port
  end
end
