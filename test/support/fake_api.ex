defmodule Expim.Test.FakeApi do
  @moduledoc false

  alias Expim.Format

  @agent __MODULE__

  def ensure_started do
    case Process.whereis(@agent) do
      nil ->
        {:ok, pid} =
          Agent.start_link(
            fn ->
              %{
                count: 0,
                completed: 0,
                requests: [],
                mode: "correct",
                delay_ms: 0,
                field: "comment",
                values: "both"
              }
            end,
            name: @agent
          )

        pid

      pid ->
        pid
    end
  end

  def reset do
    ensure_started()

    Agent.update(@agent, fn state ->
      %{
        state
        | count: 0,
          completed: 0,
          requests: [],
          mode: "correct",
          delay_ms: 0,
          field: "comment",
          values: "both"
      }
    end)

    :ok
  end

  def set_mode(params) when is_map(params) do
    ensure_started()

    mode = to_string(Map.get(params, "mode", "correct"))
    delay_ms = parse_int(Map.get(params, "delay_ms")) || default_delay(mode)
    {field, values} = substitution_settings(mode, params)

    Agent.update(@agent, fn state ->
      %{
        state
        | mode: mode,
          delay_ms: delay_ms,
          field: field,
          values: values
      }
    end)

    :ok
  end

  def state do
    ensure_started()
    Agent.get(@agent, & &1)
  end

  def count, do: state().count
  def completed, do: state().completed

  def record_and_capture(body) do
    ensure_started()

    Agent.get_and_update(@agent, fn state ->
      settings = %{
        mode: state.mode,
        delay_ms: state.delay_ms,
        field: state.field,
        values: state.values
      }

      request = %{
        "method" => "POST",
        "path" => "/chat/completions",
        "body" => body,
        "received_at" => DateTime.to_iso8601(DateTime.utc_now())
      }

      {settings, %{state | count: state.count + 1, requests: state.requests ++ [request]}}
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
    data = extract_data(body)

    products =
      Enum.map(data["products"], fn product ->
        selected = product["forecast"]["selected"]
        deficit = selected["deficit"]
        risk_product = deficit > 0
        stock = product["stock"]
        demand = selected["demand"]
        leftover = selected["leftover"]
        first = selected["first_shortage"]
        transit = product["purchases"]["order_in_transit"]
        risk = selected["risk"]

        verdict = if risk_product, do: "Есть риск дефицита", else: "Риска дефицита нет"
        action_kind = if risk_product, do: "expedite", else: "keep"

        basis =
          cond do
            risk_product ->
              "Продажи растут. На складе #{stock} шт. при ожидаемом спросе #{demand} шт. до 07.01 не хватит #{deficit} шт. Под риском #{Format.int(risk)} ₽."

            leftover == 0 ->
              "На складе #{stock} шт. при ожидаемом спросе #{demand} шт. до 07.01 запаса хватает без резерва. Под риском 0 ₽."

            true ->
              "На складе #{stock} шт. при ожидаемом спросе #{demand} шт. до 07.01 останется #{leftover} шт. Под риском 0 ₽."
          end

        action =
          cond do
            risk_product ->
              "Уточнить у поставщика, можно ли получить #{deficit} шт. до начала продаж #{first}."

            leftover == 0 ->
              "Следить за продажами и проверять запас."

            transit == 0 ->
              "Проверять запас по мере продаж."

            true ->
              "Оставить заказ без изменений."
          end

        changes =
          if risk_product do
            remaining = transit - deficit

            "Пока перенос не подтверждён. Если поставщик согласится, 07.01 приедут оставшиеся #{remaining} шт."
          else
            "В праздники спрос может отличаться от прошлогоднего."
          end

        summary_comment =
          if risk_product do
            "Продажи растут. Уже #{first} товара может не хватить. Узнайте сегодня, можно ли получить #{deficit} из заказанных #{transit} шт. до начала продаж в этот день."
          else
            nil
          end

        %{
          "id" => product["id"],
          "verdict" => verdict,
          "action_kind" => action_kind,
          "deficit" => deficit,
          "leftover" => leftover,
          "first_shortage" => first,
          "risk" => risk,
          "expedite_qty" => if(risk_product, do: deficit, else: 0),
          "basis" => basis,
          "action" => action,
          "changes" => changes,
          "summary_comment" => summary_comment
        }
      end)

    %{"products" => products}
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
    content = user["content"] || ""

    case Regex.run(~r/ДАННЫЕ_JSON:\n(.*?)\nКОНЕЦ_ДАННЫХ/s, content, capture: :all_but_first) do
      [json] -> Jason.decode!(json)
      _ -> %{"products" => []}
    end
  end

  def build_variant(mode, body, settings) do
    response = correct_response(body)
    data = extract_data(body)

    case mode do
      "correct" ->
        response

      "order_advice" ->
        advise_completed_order(response, data)

      "f15_correct" ->
        f15_correct_response(response, data)

      "missing_basis" ->
        mutate_white_field(response, "basis", :missing)

      "empty_basis" ->
        mutate_white_field(response, "basis", :empty)

      "wrong_type_basis" ->
        mutate_white_field(response, "basis", :wrong_type)

      "missing_action" ->
        mutate_white_field(response, "action", :missing)

      "empty_action" ->
        mutate_white_field(response, "action", :empty)

      "wrong_type_action" ->
        mutate_white_field(response, "action", :wrong_type)

      "missing_changes" ->
        mutate_white_field(response, "changes", :missing)

      "empty_changes" ->
        mutate_white_field(response, "changes", :empty)

      "wrong_type_changes" ->
        mutate_white_field(response, "changes", :wrong_type)

      "incomplete" ->
        %{response | "products" => Enum.drop(response["products"], 1)}

      "bad_verdict" ->
        update_first(response, fn product ->
          verdict =
            if product["verdict"] == "Есть риск дефицита",
              do: "Риска дефицита нет",
              else: "Есть риск дефицита"

          Map.put(product, "verdict", verdict)
        end)

      "bad_action_kind" ->
        update_first(response, fn product ->
          kind = if product["action_kind"] == "expedite", do: "keep", else: "expedite"
          Map.put(product, "action_kind", kind)
        end)

      "bad_number" ->
        update_first(response, fn product ->
          Map.put(product, "basis", "Ожидаемый спрос 999 шт.")
        end)

      "bad_date" ->
        update_first(response, fn product ->
          Map.put(product, "basis", "Первая нехватка 29.12, ожидаемый спрос 630 шт.")
        end)

      "bad_structured_number" ->
        update_first(response, fn product ->
          Map.put(product, "deficit", product["deficit"] + 1)
        end)

      "substitution" ->
        substitute(response, data, settings.field, settings.values)

      "substitution_comment" ->
        substitute(response, data, "comment", settings.values)

      "substitution_action" ->
        substitute(response, data, "action", settings.values)

      "substitution_basis" ->
        substitute(response, data, "basis", settings.values)

      _ ->
        response
    end
  end

  defp substitute(response, data, field, values) do
    risk_index =
      Enum.find_index(response["products"], fn product -> product["deficit"] > 0 end) || 0

    product = Enum.at(response["products"], risk_index)
    data_product = Enum.find(data["products"] || [], &(&1["id"] == product["id"])) || %{}
    selected = get_in(data_product, ["forecast", "selected"]) || %{}
    scenarios = get_in(data_product, ["forecast", "scenarios"]) || []
    other = Enum.find(scenarios, fn scenario -> scenario["id"] != selected["id"] end) || selected

    good_deficit = selected["deficit"] || 0
    good_date = selected["first_shortage"] || "27.12"
    bad_deficit = other["deficit"] || good_deficit
    bad_date = other["first_shortage"] || good_date

    used_deficit =
      if values in ["both", "qty"], do: bad_deficit, else: good_deficit

    used_date =
      if values in ["both", "date"], do: bad_date, else: good_date

    updated =
      case field do
        "comment" ->
          text =
            "Уже #{used_date} товара может не хватить. Узнайте, можно ли получить #{used_deficit} из заказанных #{data_product["purchases"]["order_in_transit"]} шт. до начала продаж в этот день."

          Map.put(product, "summary_comment", text)

        "action" ->
          text = "Получить #{used_deficit} шт. до начала продаж #{used_date}."
          Map.put(product, "action", text)

        _ ->
          text =
            "Дефицит #{used_deficit} шт. Первая нехватка #{used_date}."

          Map.put(product, "basis", text)
      end

    %{response | "products" => List.replace_at(response["products"], risk_index, updated)}
  end

  defp mutate_white_field(response, field, action) do
    products =
      Enum.map(response["products"], fn product ->
        if product["id"] == "white_musk" do
          case action do
            :missing -> Map.delete(product, field)
            :empty -> Map.put(product, field, "")
            :wrong_type -> Map.put(product, field, 123)
          end
        else
          product
        end
      end)

    %{response | "products" => products}
  end

  defp f15_correct_response(response, data) do
    product_data = Enum.find(data["products"] || [], &(&1["id"] == "white_musk")) || %{}
    selected = get_in(product_data, ["forecast", "selected"]) || %{}
    stock = product_data["stock"]
    demand = selected["demand"]
    deficit = selected["deficit"]
    first = selected["first_shortage"]
    leftover = selected["leftover"]
    transit = get_in(product_data, ["purchases", "order_in_transit"])

    basis =
      if is_integer(deficit) and deficit > 0 do
        "На складе #{stock} шт. При спросе #{demand} партия #{transit} шт. придёт только 07.01, с #{first} не хватит #{deficit} шт."
      else
        "На складе #{stock} шт. При спросе #{demand} партия #{transit} шт. придёт только 07.01, остаток #{leftover} шт."
      end

    products =
      Enum.map(response["products"], fn product ->
        if product["id"] == "white_musk", do: Map.put(product, "basis", basis), else: product
      end)

    %{response | "products" => products}
  end

  defp advise_completed_order(response, data) do
    completed =
      for product <- data["products"],
          product["purchases"]["order_in_transit"] == 0,
          do: product["id"]

    products =
      Enum.map(response["products"], fn product ->
        if product["id"] in completed,
          do: Map.put(product, "action", "Ускорить поставку из заказа."),
          else: product
      end)

    %{response | "products" => products}
  end

  defp update_first(response, fun) do
    case response["products"] do
      [first | rest] -> %{response | "products" => [fun.(first) | rest]}
      [] -> response
    end
  end

  defp substitution_settings(mode, params) do
    case mode do
      "substitution_comment" ->
        {"comment", to_string(Map.get(params, "values", "both"))}

      "substitution_action" ->
        {"action", to_string(Map.get(params, "values", "both"))}

      "substitution_basis" ->
        {"basis", to_string(Map.get(params, "values", "both"))}

      "substitution_partial" ->
        {to_string(Map.get(params, "field", "comment")),
         to_string(Map.get(params, "values", "qty"))}

      "substitution" ->
        {to_string(Map.get(params, "field", "comment")),
         to_string(Map.get(params, "values", "both"))}

      _ ->
        {to_string(Map.get(params, "field", "comment")),
         to_string(Map.get(params, "values", "both"))}
    end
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
      body_params = decode_json(raw)
      params = Map.merge(body_params, conn.query_params)
      FakeApi.set_mode(params)
      state = FakeApi.state()

      json(conn, 200, %{
        "mode" => state.mode,
        "delay_ms" => state.delay_ms,
        "field" => state.field,
        "values" => state.values
      })
    else
      state = FakeApi.state()

      json(conn, 200, %{
        "mode" => state.mode,
        "delay_ms" => state.delay_ms,
        "field" => state.field,
        "values" => state.values
      })
    end
  end

  defp handle_completion(conn) do
    {:ok, raw, conn} = read_body(conn, length: 2_000_000)
    body = decode_json(raw)
    settings = FakeApi.record_and_capture(body)
    started = System.monotonic_time(:millisecond)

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
            "completion_tokens" => 8192,
            "total_tokens" => 8203
          })

        json_raw(conn, 200, envelope)

      "invalid_envelope_json" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, "{not-json")

      "invalid_envelope" ->
        FakeApi.mark_completed()
        json_raw(conn, 200, Jason.encode!(%{"choices" => []}))

      "delay" ->
        if settings.delay_ms > 0, do: Process.sleep(settings.delay_ms)
        FakeApi.mark_completed()
        send_variant(conn, "correct", body, settings)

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
