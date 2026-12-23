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
        Map.put(product, "changes", "Ожидаемый дефицит наступит 29.12.")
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

  test "numbers before punctuation are extracted and still validated" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    for {field, text} <- [
          {"basis", "Не хватит 380, нехватка начнётся 27.12."},
          {"basis", "Не хватит 380."},
          {"action", "Уточните у поставщика досрочную поставку, нужно 380."},
          {"summary_comment",
           "Уже 27.12 не хватит 410 шт. Узнайте, можно ли получить 380, пока есть время."}
        ] do
      mutated = update_product(response, "white_musk", &Map.put(&1, field, text))

      assert {:error, _} = Validator.validate(mutated, payload),
             "expected rejection for #{field}: #{text}"
    end

    correct_comment =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "summary_comment", "С 27.12 не хватит 410. Уточните досрочную доставку.")
      end)

    assert {:ok, _} = Validator.validate(correct_comment, payload)

    correct_action =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "action", "Нужно 410, до начала продаж 27.12.")
      end)

    assert {:ok, _} = Validator.validate(correct_action, payload)

    correct_basis =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "basis", "Не хватит 410, первая нехватка 27.12.")
      end)

    assert {:ok, _} = Validator.validate(correct_basis, payload)

    for text <- ["Дефицит 410,5 шт. до 27.12.", "Дефицит 410.5 шт. до 27.12."] do
      decimal = update_product(response, "white_musk", &Map.put(&1, "basis", text))
      assert {:error, :bad_fact} = Validator.validate(decimal, payload)
    end
  end

  test "dates with month names are parsed and validated in all three fields" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    for {field, text} <- [
          {"basis", "Не хватит 410 шт., нехватка начнётся 28 декабря."},
          {"action", "Получить 410 шт. до 28 декабря, первая нехватка 27.12."},
          {"summary_comment", "Не хватит 410 шт. с 27.12. Получите партию до 28 декабря."}
        ] do
      mutated = update_product(response, "white_musk", &Map.put(&1, field, text))

      assert {:error, _} = Validator.validate(mutated, payload),
             "expected rejection for #{field}: #{text}"
    end

    correct =
      response
      |> update_product("white_musk", fn product ->
        Map.merge(product, %{
          "summary_comment" => "27 декабря не хватит 410 шт. Уточните досрочную доставку.",
          "action" => "Получить 410 шт. до 27 декабря.",
          "basis" => "Не хватит 410 шт., первая нехватка 27 декабря."
        })
      end)

    assert {:ok, _} = Validator.validate(correct, payload)
  end

  test "strict rules for comment and action match the prompt restrictions" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    stock_comment =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "summary_comment", "На складе 220 шт., 27.12 не хватит 410 шт.")
      end)

    assert {:error, :bad_fact} = Validator.validate(stock_comment, payload)

    date_action =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "action", "Сегодня, 23.12, уточните доставку 410 шт. до 27.12.")
      end)

    assert {:error, :bad_fact} = Validator.validate(date_action, payload)

    stock_basis =
      update_product(response, "white_musk", fn product ->
        Map.put(
          product,
          "basis",
          "На складе 220 шт. при спросе 630 шт., дефицит 410 шт., маржа 350 ₽, риск 143 500 ₽."
        )
      end)

    assert {:ok, _} = Validator.validate(stock_basis, payload)
  end

  test "weekly dynamics and previous typical day are valid facts" do
    {payload, response} =
      response_for(%{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360})

    basis =
      update_product(response, "white_musk", fn product ->
        Map.put(
          product,
          "basis",
          "Продажи выросли: типичный день был 22, сейчас 28; недели 259, 273, 287, 301; дефицит 510 шт., риск 178 500 ₽."
        )
      end)

    assert {:ok, _} = Validator.validate(basis, payload)

    comment =
      update_product(response, "white_musk", fn product ->
        Map.put(
          product,
          "summary_comment",
          "Продажи выросли: 259, 273, 287, 301 шт. за недели. Уже 25.12 не хватит 510 шт."
        )
      end)

    assert {:ok, _} = Validator.validate(comment, payload)
  end

  test "wrong dates written as 28/12, 28-12, 28-му декабря and 28-го числа are rejected" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    for text <- [
          "Не хватит 410 шт., нехватка 28/12.",
          "Не хватит 410 шт., нехватка 28-12.",
          "Не хватит 410 шт., нехватка 28-му декабря.",
          "Не хватит 410 шт., нехватка 28-го числа."
        ] do
      mutated = update_product(response, "white_musk", &Map.put(&1, "basis", text))
      assert {:error, _} = Validator.validate(mutated, payload), "expected rejection for: #{text}"
    end

    for text <- [
          "Не хватит 410 шт., нехватка 27/12.",
          "Не хватит 410 шт., нехватка 27-12.",
          "Не хватит 410 шт., нехватка 27-му декабря."
        ] do
      mutated = update_product(response, "white_musk", &Map.put(&1, "basis", text))
      assert {:ok, _} = Validator.validate(mutated, payload), "expected acceptance for: #{text}"
    end

    correct_day_only =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "basis", "Не хватит 410 шт., нехватка 27-го числа.")
      end)

    assert {:ok, _} = Validator.validate(correct_day_only, payload)
  end

  test "other scenario forecast numbers and dates are rejected even when they match historical facts" do
    {payload, response} =
      response_for(%{"white_musk" => 320, "black_vanilla" => 420, "bergamot" => 360})

    assert {:ok, result} = Validator.validate(response, payload)
    assert result["white_musk"]["deficit"] == 310
    assert result["white_musk"]["first_shortage"] == "29.12"

    for text <- [
          "На складе 320 шт. при ожидаемом спросе 630 шт. до 07.01 не хватит 280 шт. Первая нехватка 31.12.",
          "Дефицит 280 шт., нехватка 31.12.",
          "Дефицит 280 шт.",
          "Первая нехватка 31.12."
        ] do
      mutated = update_product(response, "white_musk", &Map.put(&1, "basis", text))
      assert {:error, _} = Validator.validate(mutated, payload), "expected rejection for: #{text}"
    end

    for text <- [
          "Продажи Wildberries 280 шт.; в прошлом сезоне 31 декабря спрос вырос до 40.",
          "На складе 320 шт., продажи Ozon 784 шт., Wildberries 280 шт.; 31 декабря прошлого сезона спрос был 40 шт.",
          "Дефицит 310 шт., первая нехватка 29.12, под риском 108 500 ₽."
        ] do
      mutated = update_product(response, "white_musk", &Map.put(&1, "basis", text))
      assert {:ok, _} = Validator.validate(mutated, payload), "expected acceptance for: #{text}"
    end
  end

  test "transit quantity is accepted near demand and forecast words at any stock" do
    for {stock, basis} <- [
          {120,
           "На складе 120 шт. При спросе 630 партия 600 шт. придёт только 07.01, с 25.12 не хватит 510 шт."},
          {220,
           "На складе 220 шт. При спросе 630 партия 600 шт. придёт только 07.01, с 27.12 не хватит 410 шт."},
          {720,
           "На складе 720 шт. При спросе 630 партия 600 шт. придёт только 07.01, остаток 90 шт."}
        ] do
      {payload, response} =
        response_for(%{"white_musk" => stock, "black_vanilla" => 420, "bergamot" => 360})

      mutated = update_product(response, "white_musk", &Map.put(&1, "basis", basis))
      assert {:ok, _} = Validator.validate(mutated, payload), "expected acceptance for #{basis}"
    end

    for stock <- [120, 220, 720] do
      {payload, response} =
        response_for(%{"white_musk" => stock, "black_vanilla" => 420, "bergamot" => 360})

      mutated =
        update_product(response, "white_musk", fn product ->
          Map.put(product, "basis", "Спрос вырос, партия 600 шт. придёт 07.01.")
        end)

      assert {:ok, _} = Validator.validate(mutated, payload),
             "expected acceptance for stock #{stock}"
    end

    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    comment =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "summary_comment", "По прогнозу 410 из 600 шт. нужны до 27.12.")
      end)

    assert {:ok, _} = Validator.validate(comment, payload)

    substituted =
      update_product(response, "white_musk", fn product ->
        Map.put(
          product,
          "basis",
          "На складе 220 шт. При спросе 630 партия 600 шт. придёт только 07.01, с 28.12 не хватит 380 шт."
        )
      end)

    assert {:error, _} = Validator.validate(substituted, payload)
  end

  test "forecast boundary dates are accepted in basis for every product" do
    {payload, response} =
      response_for(%{"white_musk" => 120, "black_vanilla" => 420, "bergamot" => 360})

    texts = [
      {"white_musk",
       "На складе 120 шт. Период с 23 декабря по 6 января, с 1 января по 6 января, до 31.12 и до 06.01, с 01.01, не хватит 510 шт., первая нехватка 25.12."},
      {"black_vanilla",
       "На складе 420 шт. Период с 23 декабря по 6 января, с 1 января, с 01.01, до 31.12, до 06.01: спрос 300 шт., останется 120 шт."},
      {"bergamot",
       "На складе 360 шт. Период с 23 декабря по 6 января, с 1 января, с 01.01, до 31.12, до 06.01: спрос 225 шт., останется 135 шт."}
    ]

    for {product_id, text} <- texts do
      mutated = update_product(response, product_id, &Map.put(&1, "basis", text))

      assert {:ok, _} = Validator.validate(mutated, payload),
             "expected acceptance for #{product_id}: #{text}"
    end
  end

  test "forecast boundary dates remain restricted in deficit comment and action" do
    {payload, response} =
      response_for(%{"white_musk" => 220, "black_vanilla" => 420, "bergamot" => 360})

    for {field, text} <- [
          {"summary_comment", "Уже 27.12 не хватит 410 шт. Спрос с 1 января упадёт."},
          {"action", "Получить 410 шт. до 27.12, с 1 января ускорить поставку."}
        ] do
      mutated = update_product(response, "white_musk", &Map.put(&1, field, text))
      field_atom = if field == "summary_comment", do: :summary_comment, else: :action

      assert {:error, :bad_fact} = Validator.validate(mutated, payload)

      assert {:error,
              %{
                stage: :validation,
                code: :bad_date,
                field: ^field_atom,
                product_id: "white_musk"
              }} = Validator.validate_detailed(mutated, payload)
    end

    basis =
      update_product(response, "white_musk", fn product ->
        Map.put(product, "basis", "Спрос с 1 января упадёт, с 27.12 не хватит 410 шт.")
      end)

    assert {:ok, _} = Validator.validate(basis, payload)
  end

  test "boundary dates cannot replace the shortage date while period boundaries stay valid" do
    {payload_360, response_360} =
      response_for(%{"white_musk" => 360, "black_vanilla" => 420, "bergamot" => 360})

    for text <- ["С 1 января не хватит 270 шт.", "Первая нехватка 1 января."] do
      mutated = update_product(response_360, "white_musk", &Map.put(&1, "basis", text))
      assert {:error, :bad_fact} = Validator.validate(mutated, payload_360)

      assert {:error,
              %{
                stage: :validation,
                code: :other_scenario_fact,
                field: :basis,
                product_id: "white_musk"
              }} = Validator.validate_detailed(mutated, payload_360)
    end

    correct_360 =
      update_product(response_360, "white_musk", fn product ->
        Map.put(product, "basis", "Дефицит 270 шт., первая нехватка 30.12.")
      end)

    assert {:ok, _} = Validator.validate(correct_360, payload_360)

    {payload_320, response_320} =
      response_for(%{"white_musk" => 320, "black_vanilla" => 420, "bergamot" => 360})

    boundary_320 =
      update_product(response_320, "white_musk", fn product ->
        Map.put(product, "basis", "Прогноз до 31.12 — 50 шт. в день.")
      end)

    assert {:ok, _} = Validator.validate(boundary_320, payload_320)

    wrong_320 =
      update_product(response_320, "white_musk", fn product ->
        Map.put(product, "basis", "Первая нехватка 31.12.")
      end)

    assert {:error, :bad_fact} = Validator.validate(wrong_320, payload_320)
  end
end

defmodule Expim.AnalystValidatorOrderTest do
  use ExUnit.Case, async: true

  alias Expim.{Analyst, Inventory}
  alias Expim.Analyst.Validator
  alias Expim.Test.FakeApi

  defp response_for(white_stock, from_order) do
    stocks = %{"white_musk" => white_stock, "black_vanilla" => 325, "bergamot" => 360}
    payload = Inventory.build_payload(stocks, from_order)
    {payload, FakeApi.correct_response(Analyst.request_body(payload))}
  end

  defp put_white(response, field, text) do
    products =
      Enum.map(response["products"], fn
        %{"id" => "white_musk"} = product -> Map.put(product, field, text)
        product -> product
      end)

    %{response | "products" => products}
  end

  test "prices, costs, promotions and order quantities are accepted facts" do
    {payload, response} = response_for(220, %{"white_musk" => 100})

    text =
      "Цена 1 490 ₽, закупка 900 ₽, комиссии и доставка 240 ₽. " <>
        "Заказ 600 шт., принято из него 100 шт., в пути 500 шт."

    assert {:ok, _} = Validator.validate(put_white(response, "basis", text), payload)

    vanilla_promo = "Акции: 01.12 по 1 090 ₽ продали 45 шт., 22.12 по 1 050 ₽ продали 100 шт."

    vanilla =
      update_in(response["products"], fn products ->
        Enum.map(products, fn
          %{"id" => "black_vanilla"} = product -> Map.put(product, "changes", vanilla_promo)
          product -> product
        end)
      end)

    assert {:ok, _} = Validator.validate(vanilla, payload)

    for foreign <- ["Цена 1 380 ₽.", "Акция 05.12.", "В пути 470 шт."] do
      assert {:error, :bad_fact} =
               Validator.validate(put_white(response, "basis", foreign), payload),
             "expected rejection for #{foreign}"
    end
  end

  test "stock that lasts exactly is accepted without advice to speed up" do
    {payload, response} = response_for(630, %{})
    assert {:ok, result} = Validator.validate(response, payload)

    white = result["white_musk"]
    assert {white["deficit"], white["leftover"]} == {0, 0}
    refute white["action"] =~ ~r/ускор|перенес/iu
  end

  test "advice about a fully received order is rejected, stock control is accepted" do
    {payload, response} = response_for(720, %{"white_musk" => 600})
    assert {:ok, _} = Validator.validate(response, payload)

    for rejected <- [
          "Ускорить поставку из заказа.",
          "Перенесите поставку раньше.",
          "Оставить заказ без изменений.",
          "Сохраняйте партию без изменений.",
          "Заказ оставить без изменений.",
          "Не нужно ждать, ускорьте поставку."
        ] do
      assert {:error, %{code: :order_complete, product_id: "white_musk", field: :action}} =
               Validator.validate_detailed(put_white(response, "action", rejected), payload),
             "expected rejection for #{rejected}"
    end

    for accepted <- [
          "Проверяйте запас по мере продаж.",
          "Следить за продажами и проверять остаток.",
          "Ускорять поставку не нужно.",
          "Переносить поставку незачем, проверяйте запас.",
          "Не переносите поставку, проверяйте запас."
        ] do
      assert {:ok, _} = Validator.validate(put_white(response, "action", accepted), payload),
             "expected acceptance for #{accepted}"
    end
  end

  test "order advice stays allowed while part of the order is in transit" do
    {payload, response} = response_for(720, %{})

    assert {:ok, _} =
             Validator.validate(
               put_white(response, "action", "Оставить заказ без изменений."),
               payload
             )
  end
end
