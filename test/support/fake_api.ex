defmodule Expim.Test.FakeApi do
  @moduledoc false

  @agent __MODULE__
  @settings %{mode: "correct", delay_ms: 0, product: "black_vanilla", field: "basis", text: nil}

  def ensure_started do
    case Process.whereis(@agent) do
      nil ->
        initial = Map.merge(@settings, %{count: 0, completed: 0, requests: []})
        {:ok, pid} = Agent.start_link(fn -> initial end, name: @agent)
        pid

      pid ->
        pid
    end
  end

  def reset do
    ensure_started()

    Agent.update(@agent, fn state ->
      state |> Map.merge(@settings) |> Map.merge(%{count: 0, completed: 0, requests: []})
    end)
  end

  def set_mode(params) when is_map(params) do
    ensure_started()
    mode = to_string(Map.get(params, "mode", "correct"))

    settings = %{
      mode: mode,
      delay_ms: parse_int(Map.get(params, "delay_ms")) || default_delay(mode),
      product: Map.get(params, "product", @settings.product),
      field: Map.get(params, "field", @settings.field),
      text: Map.get(params, "text")
    }

    Agent.update(@agent, &Map.merge(&1, settings))
  end

  def state do
    ensure_started()
    Agent.get(@agent, & &1)
  end

  def settings, do: Map.take(state(), Map.keys(@settings))

  def count, do: state().count
  def completed, do: state().completed

  def record_and_capture(body) do
    ensure_started()

    Agent.get_and_update(@agent, fn state ->
      request = %{
        "method" => "POST",
        "path" => "/chat/completions",
        "body" => body,
        "received_at" => DateTime.to_iso8601(DateTime.utc_now())
      }

      {Map.take(state, Map.keys(@settings)),
       %{state | count: state.count + 1, requests: state.requests ++ [request]}}
    end)
  end

  def mark_completed do
    ensure_started()
    Agent.update(@agent, fn state -> %{state | completed: state.completed + 1} end)
  end

  def requests do
    state().requests
  end

  def correct_response(body) do
    %{"products" => Enum.map(extract_data(body)["products"], &correct_product/1)}
  end

  defp correct_product(product) do
    %{"deficit" => deficit, "leftover" => leftover} = product["forecast"]
    transit = product["order"]["in_transit"]

    {verdict, action_kind, basis, action, changes, comment} =
      cond do
        deficit > 0 ->
          {"Есть риск дефицита", "expedite",
           "Продажи устойчиво растут, до поставки товара не хватит.",
           "Узнайте у поставщика, можно ли получить недостающее из заказа раньше.",
           "Срок пока не подтверждён, решение зависит от ответа поставщика.",
           "Спрос растёт быстрее запаса. Уточните у поставщика раннюю поставку."}

        leftover > 0 and transit > 0 ->
          {"Риска дефицита нет", "keep", "Запаса хватает до поставки, спрос ровный.",
           "Оставьте заказ без изменений.", "Решение изменится, если спрос заметно вырастет.",
           nil}

        leftover == 0 ->
          {"Риска дефицита нет", "watch", "Запаса хватает без резерва.",
           "Следите за продажами и проверяйте запас.", "Всплеск спроса оставит склад без товара.",
           nil}

        true ->
          {"Риска дефицита нет", "watch", "Запаса хватает, заказ уже получен.",
           "Следите за продажами и проверяйте запас.",
           "Решение изменится, если спрос заметно вырастет.", nil}
      end

    %{
      "id" => product["id"],
      "verdict" => verdict,
      "action_kind" => action_kind,
      "basis" => basis,
      "action" => action,
      "changes" => changes,
      "summary_comment" => comment
    }
  end

  def envelope_for(response_map) do
    envelope_for(response_map, "stop", %{
      "prompt_tokens" => 1,
      "completion_tokens" => 1,
      "total_tokens" => 2
    })
  end

  def envelope_for(response_map, finish_reason, usage) do
    content = Jason.encode!(response_map)

    %{
      "id" => "chatcmpl-expim-test",
      "object" => "chat.completion",
      "choices" => [
        %{
          "index" => 0,
          "message" => %{"role" => "assistant", "content" => content},
          "finish_reason" => finish_reason
        }
      ],
      "usage" => usage
    }
    |> Jason.encode!()
  end

  def extract_data(body) do
    messages = body["messages"] || []
    user = Enum.find(messages, fn message -> message["role"] == "user" end) || %{}

    case Jason.decode(user["content"] || "") do
      {:ok, %{"products" => products} = data} when is_list(products) -> data
      _ -> %{"products" => []}
    end
  end

  def build_variant(mode, body, settings) do
    response = correct_response(body)
    targets = String.split(settings.product, ",")
    field = settings.field

    case mode do
      "text" ->
        update_product(response, targets, &Map.put(&1, field, settings.text))

      "bad_number" ->
        update_product(response, targets, &Map.put(&1, field, "Ожидаемый спрос 999 шт."))

      "bad_verdict" ->
        update_product(response, targets, &Map.put(&1, "verdict", "Спорный вывод"))

      "bad_action_kind" ->
        update_product(response, targets, &Map.put(&1, "action_kind", "buy"))

      "missing_field" ->
        update_product(response, targets, &Map.delete(&1, field))

      "empty_field" ->
        update_product(response, targets, &Map.put(&1, field, " "))

      "wrong_type" ->
        update_product(response, targets, &Map.put(&1, field, 123))

      "missing_product" ->
        %{response | "products" => Enum.reject(response["products"], &(&1["id"] in targets))}

      "duplicate_product" ->
        copies = Enum.filter(response["products"], &(&1["id"] in targets))
        %{response | "products" => response["products"] ++ copies}

      "extra_product" ->
        foreign = %{
          "id" => "foreign",
          "verdict" => "Посторонний вывод",
          "basis" => "Посторонний товар."
        }

        %{response | "products" => [foreign | response["products"]]}

      "order_advice" ->
        completed =
          for %{"id" => id, "order" => %{"in_transit" => 0}} <- extract_data(body)["products"],
              do: id

        Enum.reduce(completed, response, fn id, acc ->
          update_product(acc, [id], &Map.put(&1, "action", "Ускорьте поставку из заказа."))
        end)

      _ ->
        response
    end
  end

  defp update_product(response, ids, fun) do
    products =
      Enum.map(response["products"], fn product ->
        if product["id"] in ids, do: fun.(product), else: product
      end)

    %{response | "products" => products}
  end

  defp default_delay("delay"), do: 1000
  defp default_delay("drip"), do: 5000
  defp default_delay(_), do: 0

  defp parse_int(nil), do: nil
  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _ -> nil
    end
  end

  defp parse_int(_), do: nil
end

defmodule Expim.Test.FakeApi.Router do
  @moduledoc false

  import Plug.Conn

  alias Expim.Test.FakeApi

  def init(opts), do: opts

  def call(conn, _opts) do
    conn = fetch_query_params(conn)
    path = conn.request_path

    cond do
      path == "/__health" ->
        json(conn, 200, %{"ok" => true})

      path == "/__stats" or path == "/__requests" ->
        state = FakeApi.state()

        json(conn, 200, %{
          "count" => state.count,
          "completed" => state.completed,
          "requests" => state.requests
        })

      path == "/__reset" ->
        FakeApi.reset()
        json(conn, 200, %{"ok" => true})

      path == "/__mode" ->
        handle_mode(conn)

      path == "/chat/completions" ->
        handle_completion(conn)

      true ->
        json(conn, 404, %{"error" => "not_found"})
    end
  end

  defp handle_mode(conn) do
    if conn.method in ["POST", "PUT", "PATCH"] do
      {:ok, raw, _conn} = read_body(conn)
      FakeApi.set_mode(Map.merge(decode_json(raw), conn.query_params))
    end

    json(conn, 200, FakeApi.settings())
  end

  defp handle_completion(conn) do
    {:ok, raw, conn} = read_body(conn, length: 2_000_000)
    body = decode_json(raw)
    settings = FakeApi.record_and_capture(body)
    started = System.monotonic_time(:millisecond)

    if settings.delay_ms > 0 and settings.mode != "drip" do
      Process.sleep(settings.delay_ms)
    end

    case settings.mode do
      "error" ->
        FakeApi.mark_completed()
        json(conn, 500, %{"error" => "upstream_error"})

      "disconnect" ->
        FakeApi.mark_completed()
        conn = send_chunked(conn, 200)
        _ = chunk(conn, "\n")
        Process.exit(self(), :kill)
        conn

      "empty" ->
        FakeApi.mark_completed()
        send_resp(conn, 200, "")

      "empty_content" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, envelope_with_content(""))

      "whitespace_content" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, envelope_with_content("  \n\t "))

      "truncated" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, envelope_with_content("{\"products\":["))

      "invalid_json" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, envelope_with_content("{broken}"))

      "non_object_json" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, envelope_with_content("[]"))

      "finish_length" ->
        FakeApi.mark_completed()

        envelope =
          FakeApi.correct_response(body)
          |> FakeApi.envelope_for("length", %{
            "prompt_tokens" => 11,
            "completion_tokens" => 2048,
            "total_tokens" => 2059
          })

        json_raw(conn, 200, envelope)

      "invalid_envelope_json" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, "{not-json")

      "invalid_envelope" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, Jason.encode!(%{"choices" => []}))

      "drip" ->
        drip(conn, body, settings, started)

      mode ->
        FakeApi.mark_completed()
        send_variant(conn, mode, body, settings)
    end
  end

  defp drip(conn, body, settings, started) do
    conn = send_chunked(conn, 200)
    drip_loop(conn, body, settings, started)
  end

  defp drip_loop(conn, body, settings, started) do
    elapsed = System.monotonic_time(:millisecond) - started

    if elapsed >= settings.delay_ms do
      envelope = FakeApi.build_variant("correct", body, settings) |> FakeApi.envelope_for()
      _ = chunk(conn, envelope)
      FakeApi.mark_completed()
      conn
    else
      case chunk(conn, "\n") do
        {:ok, _conn} ->
          Process.sleep(min(100, max(10, settings.delay_ms - elapsed)))
          drip_loop(conn, body, settings, started)

        {:error, _reason} ->
          FakeApi.mark_completed()
          conn
      end
    end
  end

  defp envelope_with_content(content) do
    Jason.encode!(%{
      "choices" => [
        %{
          "index" => 0,
          "message" => %{"role" => "assistant", "content" => content},
          "finish_reason" => "stop"
        }
      ],
      "usage" => %{"prompt_tokens" => 1, "completion_tokens" => 1, "total_tokens" => 2}
    })
  end

  defp send_variant(conn, mode, body, settings) do
    response = FakeApi.build_variant(mode, body, settings)
    envelope = FakeApi.envelope_for(response)
    json_raw(conn, 200, envelope)
  end

  defp json(conn, status, map), do: json_raw(conn, status, Jason.encode!(map))

  defp json_raw(conn, status, raw) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, raw)
  end

  defp decode_json(raw) when is_binary(raw) and raw != "" do
    case Jason.decode(raw) do
      {:ok, map} when is_map(map) -> map
      _ -> %{}
    end
  end

  defp decode_json(_), do: %{}
end
