defmodule Expim.AnalystValidatorTest do
  use ExUnit.Case, async: true

  alias Expim.{Analyst, Inventory}
  alias Expim.Analyst.Validator
  alias Expim.Test.FakeApi

  defp response_for(stocks) do
    payload = Inventory.build_payload(stocks)
    body = Analyst.request_body(payload)
    {payload, FakeApi.correct_response(body)}
  end

  defp update_product(response, id, fun) do
    products =
      Enum.map(response["products"], fn product ->
        if product["id"] == id, do: fun.(product), else: product
      end)

    %{response | "products" => products}
  end

  test "valid baseline response passes and contains only risk comment" do
    {payload, response} =
      response_for(%{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360})

    assert {:ok, result} = Validator.validate(response, payload)
    assert map_size(result) == 3
    assert result["white_musk"]["verdict"] == "Есть риск дефицита"
    assert result["white_musk"]["summary_comment"] =~ "25.12"
    assert result["white_musk"]["summary_comment"] =~ "510"
    assert result["black_vanilla"]["summary_comment"] == nil
    assert result["bergamot"]["summary_comment"] == nil
    assert result["white_musk"]["basis"] =~ "178 500 ₽"
  end

  test "valid +100 response with 410 and 27.12 passes" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    assert {:ok, result} = Validator.validate(response, payload)
    white = result["white_musk"]
    assert white["deficit"] == 410
    assert white["first_shortage"] == "27.12"
    assert white["risk"] == 143_500
    assert white["summary_comment"] =~ "410"
    assert white["summary_comment"] =~ "600"
    assert white["summary_comment"] =~ "27.12"
    assert white["summary_comment"] =~ "410"
    refute white["summary_comment"] =~ "143 500"
    assert white["action"] =~ "410"
    assert white["action"] =~ "27.12"
  end

  test "empty, incomplete and truncated structures are rejected" do
    {payload, response} =
      response_for(%{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360})

    assert {:error, _} = Validator.validate(%{}, payload)
    assert {:error, _} = Validator.validate(%{"products" => []}, payload)

    incomplete = %{response | "products" => Enum.take(response["products"], 2)}
    assert {:error, _} = Validator.validate(incomplete, payload)

    missing_field =
      update_product(response, "white_musk", fn product -> Map.delete(product, "basis") end)

    assert {:error, _} = Validator.validate(missing_field, payload)

    empty_text =
      update_product(response, "white_musk", fn product -> Map.put(product, "action", " ") end)

    assert {:error, _} = Validator.validate(empty_text, payload)
  end

  test "wrong verdict, action flag and structured numbers are rejected" do
    {payload, response} =
      response_for(%{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360})

    bad_verdict =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "verdict", "Риска дефицита нет")
      end)

    assert {:error, _} = Validator.validate(bad_verdict, payload)

    bad_kind =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "action_kind", "keep")
      end)

    assert {:error, _} = Validator.validate(bad_kind, payload)

    bad_deficit =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "deficit", 480)
      end)

    assert {:error, _} = Validator.validate(bad_deficit, payload)

    bad_risk =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "risk", 168_000)
      end)

    assert {:error, _} = Validator.validate(bad_risk, payload)

    bad_date =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "first_shortage", "26.12")
      end)

    assert {:error, _} = Validator.validate(bad_date, payload)
  end

  test "summary comment is rejected for a product without deficit" do
    {payload, response} =
      response_for(%{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360})

    unexpected =
      update_product(response, "black_vanilla", fn product ->
        Map.put(product, "summary_comment", "Оставить заказ без изменений.")
      end)

    assert {:error, _} = Validator.validate(unexpected, payload)
  end

  test "numbers and dates outside allowed facts are rejected" do
    {payload, response} =
      response_for(%{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360})

    bad_number =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "basis", "Ожидаемый спрос 999 шт. до 07.01.")
      end)

    assert {:error, :bad_fact} = Validator.validate(bad_number, payload)

    bad_date =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "changes", "Ожидаемый дефицит наступит 31.12.")
      end)

    assert {:error, :bad_fact} = Validator.validate(bad_date, payload)

    other_scenario =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "basis", "Дефицит 480 шт., первая нехватка 26.12.")
      end)

    assert {:error, :bad_fact} = Validator.validate(other_scenario, payload)
  end

  test "risk comment must name deficit and first shortage date and not repeat risk sum" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    without_deficit =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "summary_comment", "Уже 27.12 товара может не хватить.")
      end)

    assert {:error, :incomplete} = Validator.validate(without_deficit, payload)

    without_date =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "summary_comment", "Уже скоро может не хватить 410 шт.")
      end)

    assert {:error, :incomplete} = Validator.validate(without_date, payload)

    repeats_risk =
      update_product(response, "white_musk", fn product ->
        Map.put(
          product,
          "summary_comment",
          "Уже 27.12 не хватит 410 шт., под риском 143 500 ₽."
        )
      end)

    assert {:error, _} = Validator.validate(repeats_risk, payload)
  end

  test "risk action either names both values or avoids numbers and dates" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    generic =
      update_product(response, "white_musk", fn product ->
        Map.put(
          product,
          "action",
          "Сегодня уточнить возможность досрочной доставки у поставщика."
        )
      end)

    assert {:ok, _} = Validator.validate(generic, payload)

    only_qty =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "action", "Получить 410 шт.")
      end)

    assert {:error, :bad_action} = Validator.validate(only_qty, payload)

    only_date =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "action", "Получить доставку до 27.12.")
      end)

    assert {:error, :bad_action} = Validator.validate(only_date, payload)

    only_transit =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "action", "Учесть 600 шт. в пути.")
      end)

    assert {:error, :bad_action} = Validator.validate(only_transit, payload)
  end

  test "substitution of typical scenario values is rejected in comment, action and basis" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    variants = [
      {"both", 380, "28.12"},
      {"qty", 380, "27.12"},
      {"date", 410, "28.12"}
    ]

    for field <- ["summary_comment", "action", "basis"], {values, deficit, date} <- variants do
      text =
        case {field, values} do
          {"action", _} ->
            "Получить #{deficit} шт. до начала продаж #{date}."

          {"basis", _} ->
            "Дефицит #{deficit} шт. Первая нехватка #{date}."

          _ ->
            "Уже #{date} товара может не хватить. Узнайте сегодня, можно ли получить #{deficit} из заказанных 600 шт. до начала продаж в этот день."
        end

      mutated =
        update_product(response, "white_musk", fn product -> Map.put(product, field, text) end)

      assert {:error, _} = Validator.validate(mutated, payload),
             "expected rejection for field=#{field} values=#{values}"
    end
  end

  test "correct response with 410 from 600 before 27.12 passes words of the model" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    assert {:ok, result} = Validator.validate(response, payload)
    assert result["white_musk"]["verdict"] == "Есть риск дефицита"
    assert result["white_musk"]["changes"] =~ "190 шт."
  end

  test "valid no-risk response after +600 passes" do
    {payload, response} =
      response_for(%{"white_musk" => 720, "black_vanilla" => 420, "bergamot" => 360})

    assert {:ok, result} = Validator.validate(response, payload)
    white = result["white_musk"]
    assert white["verdict"] == "Риска дефицита нет"
    assert white["deficit"] == 0
    assert white["leftover"] == 90
    assert white["risk"] == 0
    assert white["first_shortage"] == nil
    assert white["summary_comment"] == nil
    assert white["basis"] =~ "90 шт."
    assert white["basis"] =~ "0 ₽"
  end
end
