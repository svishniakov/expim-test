defmodule Expim.AnalystValidatorTest do
  use ExUnit.Case, async: true

  alias Expim.{Analyst, Inventory}
  alias Expim.Analyst.Validator
  alias Expim.Test.FakeApi

  @ids ~w(white_musk black_vanilla bergamot)
  @risk "Есть риск дефицита"
  @no_risk "Риска дефицита нет"

  defp state(white_stock, from_order \\ %{}) do
    stocks = %{"white_musk" => white_stock, "black_vanilla" => 325, "bergamot" => 360}
    payload = Inventory.build_payload(stocks, from_order)
    {payload, FakeApi.correct_response(Analyst.request_body(payload))}
  end

  defp update(response, id, fun) do
    products =
      Enum.map(response["products"], fn product ->
        if product["id"] == id, do: fun.(product), else: product
      end)

    %{response | "products" => products}
  end

  defp put(response, id, field, value), do: update(response, id, &Map.put(&1, field, value))

  defp accepted_and_rejected(response, payload, ids \\ @ids) do
    assert {:ok, accepted, rejected} = Validator.validate(response, payload, ids)

    {accepted |> Map.keys() |> Enum.sort(),
     Enum.map(rejected, &{&1.product_id, &1.code, &1.field})}
  end

  defp assert_only_vanilla_rejected(response, payload, code, field) do
    assert accepted_and_rejected(response, payload) ==
             {["bergamot", "white_musk"], [{"black_vanilla", code, field}]}
  end

  test "each calculation state has its own verdict and action kind" do
    for {white, from_order, verdict, kind} <- [
          {120, %{}, @risk, "expedite"},
          {630, %{}, @no_risk, "watch"},
          {720, %{}, @no_risk, "keep"},
          {720, %{"white_musk" => 600}, @no_risk, "watch"}
        ] do
      {payload, response} = state(white, from_order)
      assert {:ok, accepted, []} = Validator.validate(response, payload, @ids)
      assert accepted["white_musk"]["verdict"] == verdict
      assert accepted["white_musk"]["action_kind"] == kind
      assert accepted["black_vanilla"]["action_kind"] == "keep"
      assert accepted["bergamot"]["action_kind"] == "keep"

      for other <- ~w(expedite keep watch) -- [kind] do
        wrong = put(response, "white_musk", "action_kind", other)

        assert {["bergamot", "black_vanilla"], [{"white_musk", :field_mismatch, :action_kind}]} =
                 accepted_and_rejected(wrong, payload)
      end
    end
  end

  test "only the seven stored values survive and a comment without deficit is ignored" do
    {payload, response} = state(120)

    response =
      response
      |> put("black_vanilla", "summary_comment", "999 шт.")
      |> put("black_vanilla", "deficit", 5)
      |> put("white_musk", "note", "лишнее поле")

    assert {:ok, accepted, []} = Validator.validate(response, payload, @ids)

    for result <- Map.values(accepted) do
      assert Enum.sort(Map.keys(result)) ==
               ~w(action action_kind basis changes summary_comment verdict)
    end

    assert accepted["black_vanilla"]["summary_comment"] == nil
    assert accepted["white_musk"]["summary_comment"] =~ "раннюю поставку"
  end

  test "a bad product rejects only itself" do
    {payload, response} = state(220)

    assert_only_vanilla_rejected(
      put(response, "black_vanilla", "verdict", @risk),
      payload,
      :field_mismatch,
      :verdict
    )

    assert_only_vanilla_rejected(
      update(response, "black_vanilla", &Map.delete(&1, "basis")),
      payload,
      :missing_field,
      :basis
    )

    assert_only_vanilla_rejected(
      put(response, "black_vanilla", "action", "  "),
      payload,
      :empty_field,
      :action
    )

    assert_only_vanilla_rejected(
      put(response, "black_vanilla", "changes", 5),
      payload,
      :invalid_field_type,
      :changes
    )

    missing = %{response | "products" => Enum.reject(response["products"], &vanilla?/1)}
    assert_only_vanilla_rejected(missing, payload, :missing_product, :products)

    duplicate = %{
      response
      | "products" => response["products"] ++ Enum.filter(response["products"], &vanilla?/1)
    }

    assert_only_vanilla_rejected(duplicate, payload, :duplicate_product, :products)
  end

  test "a risk product requires a summary comment" do
    {payload, response} = state(120)

    for value <- [nil, "", 7] do
      broken = put(response, "white_musk", "summary_comment", value)

      assert {["bergamot", "black_vanilla"], [{"white_musk", _code, :summary_comment}]} =
               accepted_and_rejected(broken, payload)
    end
  end

  test "foreign and unrequested products are skipped" do
    {payload, response} = state(120)
    foreign = %{"id" => "foreign", "basis" => "чужое"}
    response = %{response | "products" => [foreign, "мусор", nil] ++ response["products"]}

    assert accepted_and_rejected(response, payload) == {Enum.sort(@ids), []}

    assert accepted_and_rejected(response, payload, ["black_vanilla"]) ==
             {["black_vanilla"], []}

    assert accepted_and_rejected(%{"products" => []}, payload, ["bergamot"]) ==
             {[], [{"bergamot", :missing_product, :products}]}
  end

  test "a response without a product list gives nothing" do
    {payload, _response} = state(120)

    for response <- [%{}, %{"products" => %{}}, %{"products" => nil}] do
      assert {:error, %{code: :invalid_products}} = Validator.validate(response, payload, @ids)
    end

    assert {:error, %{code: :invalid_response}} = Validator.validate([], payload, @ids)
  end

  test "numbers in model text reject only their product" do
    {payload, response} = state(220)

    for text <- [
          "5 дней со скидкой",
          "пять дней со скидкой",
          "С 10 по 11 декабря цена была 1 190 ₽",
          "999 шт.",
          "пятьсот десять штук"
        ],
        field <- ["basis", "action", "changes"] do
      assert_only_vanilla_rejected(
        put(response, "black_vanilla", field, text),
        payload,
        :number_in_text,
        String.to_existing_atom(field)
      )
    end

    accepted = "Скидки дали короткий всплеск, в обычные дни спрос ровный"
    response = put(response, "black_vanilla", "basis", accepted)

    assert {:ok, %{"black_vanilla" => %{"basis" => ^accepted}}, []} =
             Validator.validate(response, payload, @ids)
  end

  test "digits, percent signs and numerals in any form are numbers" do
    for text <- [
          "Рост на 25%",
          "Рост в процентах: ％",
          "Осталось ½ партии",
          "два дня",
          "двух недель",
          "трёх товаров",
          "трем покупателям",
          "четырьмя партиями",
          "к пяти штукам",
          "семь дней",
          "восемью штуками",
          "одиннадцать штук",
          "двадцати дней",
          "сорок штук",
          "пятидесяти штук",
          "девяносто штук",
          "сто штук",
          "двести штук",
          "пятисот штук",
          "тысяча рублей",
          "несколько тысяч",
          "миллион",
          "сотни покупателей",
          "десятки штук",
          "ноль остатка",
          "двое суток",
          "Продажи выросли вдвое",
          "Спрос вырос втрое",
          "дважды за месяц",
          "полтора месяца",
          "половина партии",
          "наполовину",
          "треть запаса",
          "две трети",
          "четверть запаса",
          "полмесяца",
          "трёхдневная акция",
          "двухнедельный рост",
          "двукратный рост",
          "третий день",
          "к пятому дню",
          "на десятый день",
          "с первого января",
          "После второго января",
          "до первого числа",
          "Пя́ть дней",
          "ПЯТЬ дней",
          "пят\u00ADь дней"
        ] do
      assert Validator.number?(text), "expected a number in #{inspect(text)}"
    end
  end

  test "allowed words and ordinary Russian text are not numbers" do
    for text <- [
          "один из товаров",
          "одна партия и одно решение",
          "оба товара, обе площадки",
          "первый заказ и вторая партия",
          "в первую неделю января",
          "Во-первых, спрос ровный. Во-вторых, запаса хватает. В-третьих, сезон впереди.",
          "однажды и одинаково",
          "Стоит следить: сторона спроса стабильна, стало тише.",
          "Опять пятница и четверг",
          "Семья покупает подарки, семинар не влияет",
          "Остаток нулевой, запаса хватает без резерва",
          "разовый всплеск от скидок",
          "многократные покупки и неоднократный спрос",
          "пара дней и несколько недель",
          "Сотрудник поставщика подтвердит срок",
          "Пятна на этикетке не влияют на спрос"
        ] do
      refute Validator.number?(text), "false number in #{inspect(text)}"
    end
  end

  test "advice to expedite is rejected without a deficit unless negated" do
    {payload, response} = state(120)

    for text <- [
          "Ускорьте поставку из заказа.",
          "Стоит ускорить часть партии.",
          "Попросите об ускорении доставки.",
          "Перенесите поставку на более ранний срок.",
          "Договоритесь о переносе.",
          "Попробуйте получить часть заказа раньше.",
          "Узнайте, можно ли пораньше доставить партию.",
          "Запросите досрочную поставку.",
          "Сдвиньте срок поставки.",
          "Не стоит откладывать перенос поставки.",
          "Не нужно ждать, ускорьте поставку.",
          "Уточните раннюю поставку.",
          "Уточните раннюю доставку.",
          "Узнайте о ранней поставке."
        ] do
      assert_only_vanilla_rejected(
        put(response, "black_vanilla", "action", text),
        payload,
        :order_advice,
        :action
      )
    end

    for text <- [
          "Ускорять поставку не нужно.",
          "Переносить заказ незачем, оставьте как есть.",
          "Досрочная доставка не требуется.",
          "Нет необходимости получать партию раньше.",
          "Не переносите поставку.",
          "Оставьте заказ без изменений.",
          "Если спрос ускорится, проверьте запас раньше.",
          "Чтобы ускорить продажи, следите за спросом.",
          "Ранняя поставка не нужна.",
          "Уточнять раннюю доставку не нужно.",
          "Не уточняйте раннюю поставку.",
          "Ранняя доставка не потребуется.",
          "Запаса хватит без ранней поставки."
        ] do
      assert {:ok, %{"black_vanilla" => _}, []} =
               Validator.validate(
                 put(response, "black_vanilla", "action", text),
                 payload,
                 @ids
               ),
             "expected acceptance of #{inspect(text)}"
    end

    changes = put(response, "black_vanilla", "changes", "Если спрос вырастет, ускорьте поставку.")
    assert {:ok, %{"black_vanilla" => _}, []} = Validator.validate(changes, payload, @ids)

    for text <- [
          "Ускорьте часть партии, уточнив срок.",
          "Уточните раннюю поставку.",
          "Уточните раннюю доставку."
        ] do
      expedite = put(response, "white_musk", "action", text)
      assert {:ok, %{"white_musk" => _}, []} = Validator.validate(expedite, payload, @ids)
    end
  end

  test "a received order cannot be expedited, moved or kept" do
    {payload, response} = state(720, %{"white_musk" => 600})
    others = ["bergamot", "black_vanilla"]

    for text <- [
          "Ускорьте поставку из заказа.",
          "Перенесите заказ.",
          "Получите партию досрочно.",
          "Оставьте заказ без изменений.",
          "Сохраните поставку.",
          "Заказ оставить как есть.",
          "Поставку провести без изменений.",
          "Не меняйте заказ.",
          "Уточните раннюю поставку.",
          "Уточните раннюю доставку."
        ],
        field <- ["action", "changes"] do
      assert accepted_and_rejected(put(response, "white_musk", field, text), payload) ==
               {others, [{"white_musk", :order_advice, String.to_existing_atom(field)}]},
             "expected rejection of #{inspect(text)} in #{field}"
    end

    for text <- [
          "Заказ уже получен, следите за запасом.",
          "Ускорять нечего, проверяйте остаток.",
          "Заказ переносить не нужно.",
          "Следите за запасом после получения заказа.",
          "Оставьте запас под наблюдением после получения заказа.",
          "После получения заказа оставьте запас под наблюдением.",
          "Проверьте остаток приблизительно к сроку поставки.",
          "Решение изменится, если сдвинется спрос.",
          "Получить партию раньше уже не получится.",
          "Если спрос ускорится, проверьте остаток.",
          "Ранняя поставка не нужна.",
          "Уточнять раннюю доставку не нужно."
        ],
        field <- ["action", "changes"] do
      assert {:ok, %{"white_musk" => _}, []} =
               Validator.validate(put(response, "white_musk", field, text), payload, @ids),
             "expected acceptance of #{inspect(text)} in #{field}"
    end
  end

  test "the request carries only the short data of the requested products" do
    {payload, _response} = state(220, %{"white_musk" => 100})
    body = Analyst.request_body(payload)

    assert body["model"] == "deepseek-flash"
    assert body["thinking"] == %{"type" => "disabled"}
    assert body["max_tokens"] == 2048
    refute Map.has_key?(body, "reasoning_effort")

    [system, user] = body["messages"]
    assert system == %{"role" => "system", "content" => Analyst.system_prompt()}
    refute user["content"] =~ "\n"
    refute user["content"] =~ ": "

    data = Jason.decode!(user["content"])
    assert Map.keys(data) == ["products"]
    assert Enum.map(data["products"], & &1["id"]) == @ids

    for product <- data["products"] do
      assert Enum.sort(Map.keys(product)) ==
               Enum.sort(~w(id name previous_period current_period weekly_per_day regular_price
                    discount_days comparable_season expected_per_day stock order forecast))

      for period <- ["previous_period", "current_period"] do
        assert Enum.sort(Map.keys(product[period])) ==
                 ~w(ozon_per_day per_day typical_day wildberries_per_day)
      end

      assert Enum.sort(Map.keys(product["forecast"])) ==
               ~w(days_to_shortage deficit demand income_at_risk leftover)
    end

    [white, vanilla, bergamot] = data["products"]
    assert white["order"] == %{"size" => 600, "received" => 100, "in_transit" => 500}
    assert white["weekly_per_day"] == [37, 39, 41, 43]
    assert white["expected_per_day"] == %{"before_new_year" => 50, "after_new_year" => 30}
    assert white["forecast"]["days_to_shortage"] == 4
    assert white["forecast"]["income_at_risk"] == 143_500
    assert white["current_period"]["ozon_per_day"] == 28
    assert length(vanilla["discount_days"]) == 5
    assert Enum.at(vanilla["discount_days"], 1) == %{"price" => 1190, "sold" => 38}
    assert vanilla["forecast"]["days_to_shortage"] == nil
    refute bergamot["comparable_season"]

    for secret <- ["test-api-key", "purchase_cost", "fees", "scenario", "past_season", "12.2026"] do
      refute user["content"] =~ secret
    end

    refute user["content"] =~ ~r/"\d\d\.\d\d/

    subset = Analyst.request_body(payload, ["black_vanilla"])
    assert [%{"id" => "black_vanilla"}] = FakeApi.extract_data(subset)["products"]
  end

  test "the prompt asks for text without numbers, including its example" do
    [_, example] = String.split(Analyst.system_prompt(), "Пример ответа:\n\n")
    [product] = Jason.decode!(example)["products"]

    for field <- ~w(basis action changes summary_comment) do
      refute Validator.number?(product[field])
    end
  end

  defp vanilla?(product), do: product["id"] == "black_vanilla"
end
