defmodule Expim.Analyst.Validator do
  @moduledoc false

  @risk_verdict "Есть риск дефицита"
  @no_risk_verdict "Риска дефицита нет"

  @date_regex ~r/(?<!\d)(0[1-9]|[12]\d|3[01])[.\/-](0[1-9]|1[0-2])(?:[.\/-](?:19|20)\d{2})?(?!\d)/u

  @text_date_regex ~r/(?<!\d)(\d{1,2})(?:\s*-\s*(?:го|му|ую|ый|ой|ое|е))?\s+(январ[яь]|феврал[яь]|март[а]?|апрел[яь]|ма[йя]|июн[яь]|июл[яь]|август[а]?|сентябр[яь]|октябр[яь]|ноябр[яь]|декабр[яь]|янв\.?|фев\.?|мар\.?|апр\.?|июн\.?|июл\.?|авг\.?|сент\.?|сен\.?|окт\.?|ноя\.?|дек\.?)(?!\p{L})(?:\s+(?:19|20)\d{2}(?:\s*(?:года?|г\.?))?)?/iu

  @day_only_date_regex ~r/(?<!\d)(\d{1,2})(?:\s*-\s*(?:го|му|ую|ый|ой|ое|е))?\s+числа(?!\p{L})/iu

  @date_context_markers [
    "нехват",
    "не хват",
    "впервые",
    "первая",
    "первую",
    "до начала продаж",
    "срок",
    "дефицит",
    "начн",
    "останется",
    "остаток"
  ]

  @order_advice_regex ~r/ускор|перенес|перенест|перенёс|перенос|(?:остав(?:ить|ьте|ляйте|лять|ляем|им)|сохран(?:ить|ите|яйте|ять))[^.!?;:,\n]*(?:заказ|поставк|парти)|(?:заказ|поставк|парти)[^.!?;:,\n]*(?:остав(?:ить|ьте|ляйте|лять|ляем|им)|без изменени)/iu

  @negation_regex ~r/(?<!\p{L})(?:не\s+(?:нужно|надо|нужен|нужна|требуется|требуются|следует|стоит|придется|придётся)|не\s+(?:ускоряйте|переносите)|нечего|незачем|нет\s+(?:необходимости|смысла|нужды))(?!\p{L})/iu

  @number_regex ~r/(?<!\d)-?\d+(?:[ \x{00A0}\x{202F}]\d{3})*(?:[.,]\d+)?/u

  @month_numbers %{
    "января" => 1,
    "январь" => 1,
    "янв" => 1,
    "февраля" => 2,
    "февраль" => 2,
    "фев" => 2,
    "марта" => 3,
    "март" => 3,
    "мар" => 3,
    "апреля" => 4,
    "апрель" => 4,
    "апр" => 4,
    "мая" => 5,
    "май" => 5,
    "июня" => 6,
    "июнь" => 6,
    "июн" => 6,
    "июля" => 7,
    "июль" => 7,
    "июл" => 7,
    "августа" => 8,
    "август" => 8,
    "авг" => 8,
    "сентября" => 9,
    "сентябрь" => 9,
    "сент" => 9,
    "сен" => 9,
    "октября" => 10,
    "октябрь" => 10,
    "окт" => 10,
    "ноября" => 11,
    "ноябрь" => 11,
    "ноя" => 11,
    "декабря" => 12,
    "декабрь" => 12,
    "дек" => 12
  }

  def validate(response, payload) do
    case validate_detailed(response, payload) do
      {:ok, result} -> {:ok, result}
      {:error, detail} -> {:error, Map.get(detail, :legacy, :invalid)}
    end
  end

  def validate_detailed(response, payload) when is_map(response) and is_map(payload) do
    expected_payload_products = Map.get(payload, "products", [])

    with {:ok, response_products} <- extract_products(response),
         :ok <- validate_ids(response_products, expected_payload_products),
         {:ok, result} <- validate_all(response_products, expected_payload_products) do
      {:ok, result}
    end
  end

  def validate_detailed(_response, _payload),
    do: error(:structure, :invalid_response, nil, :response, :invalid)

  defp error(stage, code, product_id, field, legacy) do
    {:error, %{stage: stage, code: code, product_id: product_id, field: field, legacy: legacy}}
  end

  defp extract_products(response) do
    case Map.get(response, "products") do
      list when is_list(list) -> {:ok, list}
      _ -> error(:structure, :invalid_products, nil, :products, :incomplete)
    end
  end

  defp validate_ids(response_products, payload_products) do
    expected = Enum.map(payload_products, & &1["id"])
    actual = Enum.map(response_products, &if(is_map(&1), do: &1["id"], else: nil))

    cond do
      length(actual) != length(expected) ->
        error(:structure, :product_count, nil, :products, :incomplete)

      Enum.any?(actual, &is_nil/1) ->
        error(:structure, :product_id, nil, :products, :incomplete)

      length(Enum.uniq(actual)) != length(actual) ->
        error(:structure, :duplicate_product, nil, :products, :incomplete)

      MapSet.new(actual) != MapSet.new(expected) ->
        error(:structure, :product_id, nil, :products, :incomplete)

      true ->
        :ok
    end
  end

  defp validate_all(response_products, payload_products) do
    Enum.reduce_while(payload_products, {:ok, %{}}, fn payload_product, {:ok, acc} ->
      response_product =
        Enum.find(response_products, fn product ->
          is_map(product) and product["id"] == payload_product["id"]
        end)

      case validate_product(response_product, payload_product) do
        {:ok, verdict} -> {:cont, {:ok, Map.put(acc, payload_product["id"], verdict)}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp validate_product(response, payload_product) when is_map(response) do
    product_id = payload_product["id"]
    selected = get_in(payload_product, ["forecast", "selected"])
    deficit = selected["deficit"]
    risk_product? = deficit > 0
    expected_verdict = if risk_product?, do: @risk_verdict, else: @no_risk_verdict
    expected_action_kind = if risk_product?, do: "expedite", else: "keep"
    expected_first = selected["first_shortage"]
    expected_expedite = if risk_product?, do: deficit, else: 0

    facts = build_facts(payload_product, selected)

    with :ok <- check_field_equal(response, "verdict", expected_verdict, product_id, :verdict),
         :ok <-
           check_field_equal(
             response,
             "action_kind",
             expected_action_kind,
             product_id,
             :action_kind
           ),
         :ok <- check_field_equal(response, "deficit", deficit, product_id, :deficit),
         :ok <-
           check_field_equal(response, "leftover", selected["leftover"], product_id, :leftover),
         :ok <- check_field_equal(response, "risk", selected["risk"], product_id, :risk),
         :ok <-
           check_field_equal(
             response,
             "expedite_qty",
             expected_expedite,
             product_id,
             :expedite_qty
           ),
         :ok <- check_first_shortage(response, expected_first, product_id),
         :ok <- check_text_field(response, "basis", :basis, product_id),
         :ok <- check_text_field(response, "action", :action, product_id),
         :ok <- check_text_field(response, "changes", :changes, product_id),
         :ok <- check_comment_presence(response, risk_product?, product_id),
         :ok <- validate_general_text(response["basis"], facts, product_id, :basis),
         :ok <- validate_general_text(response["changes"], facts, product_id, :changes),
         :ok <-
           validate_action_or_comment(response, selected, facts, risk_product?, product_id),
         :ok <- validate_complete_order(response["action"], payload_product, product_id),
         {:ok, comment} <- normalize_comment(response, risk_product?) do
      {:ok,
       %{
         "verdict" => response["verdict"],
         "action_kind" => response["action_kind"],
         "deficit" => response["deficit"],
         "leftover" => response["leftover"],
         "first_shortage" => response["first_shortage"],
         "risk" => response["risk"],
         "expedite_qty" => response["expedite_qty"],
         "basis" => response["basis"],
         "action" => response["action"],
         "changes" => response["changes"],
         "summary_comment" => comment
       }}
    end
  end

  defp validate_product(_, payload_product) do
    error(:structure, :invalid_product_entry, payload_product["id"], :products, :incomplete)
  end

  defp check_field_equal(response, key, expected, product_id, field) do
    cond do
      not Map.has_key?(response, key) ->
        error(:structure, :missing_field, product_id, field, :incomplete)

      response[key] === expected ->
        :ok

      true ->
        error(:forecast, :field_mismatch, product_id, field, :mismatch)
    end
  end

  defp check_first_shortage(response, expected, product_id) do
    cond do
      not Map.has_key?(response, "first_shortage") ->
        error(:structure, :missing_field, product_id, :first_shortage, :incomplete)

      expected == nil ->
        if response["first_shortage"] == nil,
          do: :ok,
          else: error(:forecast, :field_mismatch, product_id, :first_shortage, :mismatch)

      response["first_shortage"] === expected ->
        :ok

      true ->
        error(:forecast, :field_mismatch, product_id, :first_shortage, :mismatch)
    end
  end

  defp check_text_field(response, key, field, product_id) do
    cond do
      not Map.has_key?(response, key) ->
        error(:structure, :missing_field, product_id, field, :incomplete)

      not is_binary(response[key]) ->
        error(:structure, :invalid_field_type, product_id, field, :incomplete)

      String.trim(response[key]) == "" ->
        error(:structure, :empty_field, product_id, field, :incomplete)

      true ->
        :ok
    end
  end

  defp check_comment_presence(response, true, product_id) do
    cond do
      not Map.has_key?(response, "summary_comment") ->
        error(:structure, :missing_field, product_id, :summary_comment, :incomplete)

      not is_binary(response["summary_comment"]) ->
        error(:structure, :invalid_field_type, product_id, :summary_comment, :incomplete)

      String.trim(response["summary_comment"]) == "" ->
        error(:structure, :empty_field, product_id, :summary_comment, :incomplete)

      true ->
        :ok
    end
  end

  defp check_comment_presence(response, false, product_id) do
    case Map.get(response, "summary_comment") do
      nil ->
        :ok

      "" ->
        :ok

      _ ->
        error(
          :validation,
          :unexpected_comment,
          product_id,
          :summary_comment,
          :unexpected_comment
        )
    end
  end

  defp normalize_comment(response, true), do: {:ok, response["summary_comment"]}
  defp normalize_comment(_response, false), do: {:ok, nil}

  defp validate_action_or_comment(response, selected, facts, true, product_id) do
    first = selected["first_shortage"]
    deficit_key = number_key(selected["deficit"])
    risk_key = number_key(selected["risk"])

    with {:ok, comment_nums, comment_dates} <-
           strict_tokens(response["summary_comment"], facts, product_id, :summary_comment),
         :ok <- require_present(comment_nums, deficit_key, product_id, :summary_comment),
         :ok <- require_date_present(comment_dates, first, facts, product_id, :summary_comment),
         :ok <- forbid_number(comment_nums, risk_key, product_id, :summary_comment),
         {:ok, action_nums, action_dates} <-
           strict_tokens(response["action"], facts, product_id, :action),
         :ok <-
           validate_strict_action(
             action_nums,
             action_dates,
             deficit_key,
             first,
             facts,
             product_id
           ) do
      :ok
    end
  end

  defp validate_action_or_comment(response, _selected, facts, false, product_id) do
    validate_general_text(response["action"], facts, product_id, :action)
  end

  defp validate_complete_order(action, payload_product, product_id) do
    complete? = get_in(payload_product, ["purchases", "order_in_transit"]) == 0

    if complete? and order_advice?(action),
      do: error(:validation, :order_complete, product_id, :action, :bad_action),
      else: :ok
  end

  defp order_advice?(text) do
    text
    |> String.split(~r/[.!?;:,\n]|\s(?:но|а)\s/u, trim: true)
    |> Enum.any?(fn clause ->
      Regex.match?(@order_advice_regex, clause) and not Regex.match?(@negation_regex, clause)
    end)
  end

  defp strict_tokens(text, facts, product_id, field) do
    {nums, dates} = tokenize(text)

    cond do
      not Enum.all?(nums, &MapSet.member?(facts.strict_numbers, &1)) ->
        error(:validation, :bad_number, product_id, field, :bad_fact)

      not Enum.all?(dates, &date_allowed?(&1, facts.strict_dates, facts)) ->
        error(:validation, :bad_date, product_id, field, :bad_fact)

      true ->
        with :ok <- validate_other_scenario_mentions(text, facts, product_id, field) do
          {:ok, nums, dates}
        end
    end
  end

  defp validate_strict_action(
         action_nums,
         action_dates,
         deficit_key,
         first_date,
         facts,
         product_id
       ) do
    has_any = action_nums != [] or action_dates != []

    cond do
      not has_any ->
        :ok

      Enum.member?(action_nums, deficit_key) and
          Enum.any?(action_dates, &date_matches_target?(&1, first_date, facts)) ->
        :ok

      true ->
        error(:validation, :bad_action, product_id, :action, :bad_action)
    end
  end

  defp require_present(list, value, product_id, field) do
    if Enum.member?(list, value),
      do: :ok,
      else: error(:validation, :missing_deficit_mention, product_id, field, :incomplete)
  end

  defp require_date_present(list, value, facts, product_id, field) do
    if Enum.any?(list, &date_matches_target?(&1, value, facts)),
      do: :ok,
      else: error(:validation, :missing_shortage_date, product_id, field, :incomplete)
  end

  defp date_matches_target?(token, target, facts) do
    cond do
      token == target ->
        true

      String.ends_with?(token, ".??") ->
        String.starts_with?(target, String.slice(token, 0, 2)) and
          MapSet.member?(facts.strict_dates, target)

      true ->
        false
    end
  end

  defp date_allowed?(token, allowed, facts) do
    cond do
      MapSet.member?(allowed, token) ->
        true

      String.ends_with?(token, ".??") ->
        first = facts.first_shortage

        is_binary(first) and String.starts_with?(first, String.slice(token, 0, 2)) and
          MapSet.member?(allowed, first)

      true ->
        false
    end
  end

  defp forbid_number(list, value, product_id, field) do
    if Enum.member?(list, value),
      do: error(:validation, :repeats_risk, product_id, field, :repeats_risk),
      else: :ok
  end

  defp validate_general_text(text, facts, product_id, field) do
    {nums, dates} = tokenize(text)

    cond do
      not Enum.all?(nums, &MapSet.member?(facts.general_numbers, &1)) ->
        error(:validation, :bad_number, product_id, field, :bad_fact)

      not Enum.all?(dates, &date_allowed?(&1, facts.general_dates, facts)) ->
        error(:validation, :bad_date, product_id, field, :bad_fact)

      true ->
        validate_other_scenario_mentions(text, facts, product_id, field)
    end
  end

  defp validate_other_scenario_mentions(text, facts, product_id, field) do
    forbidden_number? =
      Enum.any?(facts.other_numbers, fn {key, markers} ->
        number_in_scenario_context?(text, key, markers)
      end)

    forbidden_date? =
      Enum.any?(facts.other_dates, fn date ->
        date_in_scenario_context?(text, date)
      end)

    if forbidden_number? or forbidden_date? do
      error(:validation, :other_scenario_fact, product_id, field, :bad_fact)
    else
      :ok
    end
  end

  defp number_in_scenario_context?(text, key, markers) do
    markers_pattern = Enum.join(markers, "|")
    token_pattern = integer_token_pattern(key)

    pattern = "(?:#{markers_pattern})[^.!?\\n]{0,18}?#{token_pattern}"

    Regex.match?(Regex.compile!(pattern, "iu"), text)
  end

  defp date_in_scenario_context?(text, date) do
    [day, month] = String.split(date, ".")

    day_pattern =
      if String.starts_with?(day, "0") do
        "0?" <> String.last(day)
      else
        day
      end

    month_names =
      @month_numbers
      |> Enum.filter(fn {_name, number} -> number == String.to_integer(month) end)
      |> Enum.map(fn {name, _number} -> Regex.escape(name) end)
      |> Enum.join("|")

    numeric =
      "(?<!\\d)#{day_pattern}(?:\\.|/|-)#{month}(?:(?:\\.|/|-)(?:19|20)\\d{2})?(?!\\d)"

    text_date =
      "(?<!\\d)#{day_pattern}(?:\\s*-\\s*(?:го|му|ую|ый|ой|ое|е))?\\s+(?:#{month_names})\\.?(?!\\p{L})"

    day_only =
      "(?<!\\d)#{day_pattern}(?:\\s*-\\s*(?:го|му|ую|ый|ой|ое|е))?\\s+числа(?!\\p{L})"

    token_pattern = "(?:#{numeric}|#{text_date}|#{day_only})"
    markers_pattern = Enum.join(@date_context_markers, "|")

    pattern =
      "(?:(?:#{markers_pattern})[^.!?\\n]{0,18}?#{token_pattern}|#{token_pattern}[^.!?\\n]{0,15}?(?:#{markers_pattern}))"

    Regex.match?(Regex.compile!(pattern, "iu"), text)
  end

  defp integer_token_pattern(key) do
    digits = String.trim_leading(key, "-")
    grouped = grouped_digits(digits)

    variants =
      [digits, grouped]
      |> Enum.uniq()
      |> Enum.map(fn variant ->
        variant
        |> String.split(" ")
        |> Enum.map(&Regex.escape/1)
        |> Enum.join("[ \\x{00A0}\\x{202F}]")
      end)
      |> Enum.join("|")

    "(?<![\\d.,])(?:#{variants})(?![\\d.,])"
  end

  defp grouped_digits(digits) do
    digits
    |> String.graphemes()
    |> Enum.reverse()
    |> Enum.chunk_every(3)
    |> Enum.map(fn chunk -> chunk |> Enum.reverse() |> Enum.join() end)
    |> Enum.reverse()
    |> Enum.join(" ")
  end

  defp build_facts(payload_product, selected) do
    stats = payload_product["sales"]
    purchases = payload_product["purchases"]
    previous = stats["previous_period"]
    current = stats["current_period"]
    previous_typical = previous["typical_day"]
    current_typical = current["typical_day"]
    promos = stats["promos"] || []
    pricing = payload_product["pricing"] || %{}

    promo_numbers =
      Enum.flat_map(promos, &[&1["total_units"], &1["ozon"], &1["wildberries"]])

    weekly_dynamics = stats["weekly_dynamics"] || []

    weekly_numbers =
      Enum.flat_map(weekly_dynamics, fn week ->
        [
          week["week"],
          week["total"],
          week["avg_daily"],
          week["ozon"],
          week["wildberries"]
        ]
      end)

    sales_values =
      [
        previous["total"],
        previous["ozon"],
        previous["wildberries"],
        previous["avg_daily"],
        previous_typical["ozon"],
        previous_typical["wildberries"],
        previous_typical["total"],
        current["total"],
        current["ozon"],
        current["wildberries"],
        current["avg_daily"],
        current_typical["ozon"],
        current_typical["wildberries"],
        current_typical["total"],
        weekly_numbers,
        promo_numbers,
        28
      ]
      |> List.flatten()
      |> reject_nil()
      |> Enum.map(&number_key/1)

    pct_values =
      [
        percent_value(previous["total"], current["total"]),
        percent_value(previous["ozon"], current["ozon"]),
        percent_value(previous["wildberries"], current["wildberries"])
      ]
      |> reject_nil()
      |> Enum.map(&number_key/1)

    past_season = stats["season_comparison"] || ""
    {past_numbers, past_dates} = tokenize(past_season)

    base_values =
      (sales_values ++
         [
           payload_product["stock"],
           purchases["opening_stock"],
           purchases["received"],
           purchases["sold"],
           purchases["order_in_transit"],
           purchases["order_size"],
           purchases["received_from_order"],
           purchases["received_extra"],
           payload_product["margin_per_unit"],
           pricing["price_today"],
           pricing["regular_price"],
           pricing["purchase_cost"],
           pricing["fees_and_delivery"],
           15,
           9,
           6
         ] ++ Enum.map(promos, & &1["price"]))
      |> reject_nil()
      |> Enum.map(&number_key/1)

    base_numbers = MapSet.new(base_values ++ pct_values ++ past_numbers)

    base_dates =
      MapSet.new(
        [
          "23.12",
          "25.11",
          "22.12",
          "28.10",
          "24.11",
          "28.11",
          "18.11",
          "15.12",
          "31.12",
          "01.01",
          "06.01",
          "07.01"
        ] ++
          Enum.flat_map(weekly_dynamics, fn week -> [week["from"], week["to"]] end) ++
          Enum.map(promos, & &1["date"]) ++
          past_dates
      )

    chosen_numbers =
      [
        selected["dec_rate"],
        selected["jan_rate"],
        selected["demand"],
        selected["deficit"],
        selected["leftover"],
        selected["risk"],
        early_remaining(payload_product, selected)
      ]
      |> reject_nil()
      |> Enum.map(&number_key/1)

    chosen_first = selected["first_shortage"]
    chosen_dates = if is_binary(chosen_first), do: [chosen_first], else: []

    general_numbers = MapSet.union(base_numbers, MapSet.new(chosen_numbers))
    general_dates = MapSet.union(base_dates, MapSet.new(chosen_dates))

    sales_numbers = sales_values ++ pct_values ++ past_numbers

    strict_numbers =
      MapSet.new(
        sales_numbers ++
          [
            number_key(selected["deficit"]),
            number_key(purchases["order_in_transit"])
          ]
      )

    strict_dates = if is_binary(chosen_first), do: MapSet.new([chosen_first]), else: MapSet.new()

    %{
      general_numbers: general_numbers,
      general_dates: general_dates,
      strict_numbers: strict_numbers,
      strict_dates: strict_dates,
      first_shortage: chosen_first,
      other_numbers: other_scenario_numbers(payload_product, selected),
      other_dates: other_scenario_dates(payload_product, selected)
    }
  end

  defp other_scenario_numbers(payload_product, selected) do
    other_scenarios = other_scenarios(payload_product, selected)

    order_quantities =
      Enum.map(
        ["order_in_transit", "order_size"],
        &get_in(payload_product, ["purchases", &1])
      )

    fields = [
      {"demand", ["спрос", "прогноз"]},
      {"deficit", ["дефицит", "нехватк", "не хват", "хватит", "прогноз"]},
      {"leftover", ["останется"]},
      {"risk", ["риск", "доход"]}
    ]

    for scenario <- other_scenarios,
        {field, markers} <- fields,
        value = scenario[field],
        is_integer(value),
        value > 0,
        value != selected[field],
        value not in order_quantities do
      {Integer.to_string(value), markers}
    end
    |> Enum.uniq()
  end

  defp other_scenario_dates(payload_product, selected) do
    other_scenarios(payload_product, selected)
    |> Enum.map(& &1["first_shortage"])
    |> Enum.filter(fn date -> is_binary(date) and date != selected["first_shortage"] end)
    |> Enum.uniq()
  end

  defp other_scenarios(payload_product, selected) do
    (get_in(payload_product, ["forecast", "scenarios"]) || [])
    |> Enum.reject(&(&1["id"] == selected["id"]))
  end

  defp early_remaining(payload_product, selected) do
    transit = get_in(payload_product, ["purchases", "order_in_transit"]) || 0
    deficit = selected["deficit"] || 0

    if deficit > 0 and transit >= deficit, do: transit - deficit, else: nil
  end

  defp percent_value(previous, current) when is_number(previous) and previous > 0 do
    Float.round((current / previous - 1) * 100, 1)
  end

  defp percent_value(_, _), do: nil

  defp reject_nil(list), do: Enum.reject(list, &is_nil/1)

  defp tokenize(text) when is_binary(text) do
    numeric_dates = extract_numeric_dates(text)
    text_dates = extract_text_dates(text)
    day_only_dates = extract_day_only_dates(text)

    cleaned =
      text
      |> then(&Regex.replace(@date_regex, &1, " "))
      |> then(&Regex.replace(@text_date_regex, &1, " "))
      |> then(&Regex.replace(@day_only_date_regex, &1, " "))

    {extract_numbers(cleaned), numeric_dates ++ text_dates ++ day_only_dates}
  end

  defp tokenize(_), do: {[], []}

  defp extract_numeric_dates(text) do
    @date_regex
    |> Regex.scan(text, capture: :all_but_first)
    |> Enum.map(fn [day, month] -> day <> "." <> month end)
  end

  defp extract_day_only_dates(text) do
    @day_only_date_regex
    |> Regex.scan(text, capture: :all_but_first)
    |> Enum.map(fn [day] -> String.pad_leading(day, 2, "0") <> ".??" end)
  end

  defp extract_text_dates(text) do
    @text_date_regex
    |> Regex.scan(text, capture: :all_but_first)
    |> Enum.map(fn [day, month] ->
      month_number =
        Map.fetch!(@month_numbers, month |> String.downcase() |> String.trim_trailing("."))

      String.pad_leading(day, 2, "0") <>
        "." <> String.pad_leading(to_string(month_number), 2, "0")
    end)
  end

  defp extract_numbers(text) do
    @number_regex
    |> Regex.scan(text)
    |> Enum.map(fn [token] -> number_key_from_token(token) end)
  end

  defp number_key_from_token(token) do
    cleaned =
      token
      |> String.replace(" ", "")
      |> String.replace("\u00A0", "")
      |> String.replace("\u202F", "")
      |> String.replace(",", ".")

    case String.split(cleaned, ".", parts: 2) do
      [integer] ->
        strip_leading_zeros(integer)

      [integer, fraction] ->
        integer_part = strip_leading_zeros(integer)
        fraction_part = String.trim_trailing(fraction, "0")

        if fraction_part == "" do
          integer_part
        else
          integer_part <> "." <> fraction_part
        end
    end
  end

  defp strip_leading_zeros(integer) do
    case String.trim_leading(integer, "0") do
      "" -> "0"
      value -> value
    end
  end

  defp number_key(value) when is_integer(value), do: Integer.to_string(value)

  defp number_key(value) when is_float(value) do
    rounded = Float.round(value, 2)
    text = :erlang.float_to_binary(rounded, decimals: 2)
    text = text |> String.trim_trailing("0") |> String.trim_trailing(".")
    number_key_from_token(text)
  end

  defp number_key(value) when is_binary(value), do: number_key_from_token(value)
  defp number_key(_), do: ""
end
