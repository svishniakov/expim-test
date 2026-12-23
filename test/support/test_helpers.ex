defmodule Expim.TestHelpers do
  @moduledoc false

  def wait_until(fun, timeout \\ 4_000, interval \\ 25) do
    deadline = System.monotonic_time(:millisecond) + timeout
    do_wait(fun, deadline, interval)
  end

  defp do_wait(fun, deadline, interval) do
    if fun.() do
      :ok
    else
      if System.monotonic_time(:millisecond) >= deadline do
        raise "wait_until timeout"
      else
        Process.sleep(interval)
        do_wait(fun, deadline, interval)
      end
    end
  end

  def wait_render(view, pattern, timeout \\ 4_000) do
    wait_until(
      fn ->
        html = Phoenix.LiveViewTest.render(view)
        matches_pattern?(html, pattern)
      end,
      timeout
    )

    Phoenix.LiveViewTest.render(view)
  end

  def wait_html(fun, pattern, timeout \\ 4_000) do
    wait_until(
      fn ->
        html = fun.()
        matches_pattern?(html, pattern)
      end,
      timeout
    )

    fun.()
  end

  def matches_pattern?(html, %Regex{} = regex), do: Regex.match?(regex, html)
  def matches_pattern?(html, text) when is_binary(text), do: String.contains?(html, text)

  def operation_key(html) do
    regex =
      ~r/<input[^>]*name="operation_key"[^>]*value="([^"]+)"|<input[^>]*value="([^"]+)"[^>]*name="operation_key"/

    case Regex.run(regex, html, capture: :all_but_first) do
      captures -> Enum.find(captures, fn value -> is_binary(value) and value != "" end)
    end
  end

  def payload_for(stocks) do
    Expim.Inventory.build_payload(stocks)
  end

  def baseline_stocks do
    %{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360}
  end
end
