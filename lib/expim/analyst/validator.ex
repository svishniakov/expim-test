defmodule Expim.Analyst.Validator do
  @moduledoc false

  @risk_verdict "Есть риск дефицита"
  @no_risk_verdict "Риска дефицита нет"

  @units "двух|трех|четырех|пяти|шести|семи|восьми|девяти"
  @teens "(?:один|две|три|четыр|пят|шест|сем|восем|девят)надцат"
  @compound_prefix "дву|двух|трех|четырех|пяти|шести|семи|восьми|девяти|десяти|#{@teens}и|двадцати|тридцати|сорока|пятидесяти|шестидесяти|семидесяти|восьмидесяти|девяноста|сто"
  @adjective_ending "(?:ый|ой|ая|ое|ые|ого|ому|ым|ом|ую|ых|ыми)"
  @months "января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря"

  @numeral_words [
    "нол(?:ь|я|ю|ем|е)",
    "нул(?:ь|я|ю|ем|е|и|ей)",
    "дв(?:а|е|ух|ум|умя)",
    "тр(?:и|ех|ем|емя)",
    "четыр(?:е|ех|ем|ьмя)",
    "(?:пят|шест|сем|девят|десят)(?:ь|и|ью)",
    "восем(?:ь|ью)",
    "восьм(?:и|ью)",
    "#{@teens}(?:ь|и|ью)",
    "(?:двадцат|тридцат)(?:ь|и|ью)",
    "сорока?",
    "(?:пят|шест|сем|восем)ьдесят",
    "(?:пят|шест|сем|восьм)идесяти",
    "(?:пят|шест|сем|восем|восьм)ьюдесятью",
    "девяност[оа]",
    "ст(?:о|а|ам|ами|ах)",
    "сот",
    "двести|триста|четыреста",
    "(?:пят|шест|сем|восем|девят)ьсот",
    "(?:#{@units})(?:сот|стах)",
    "(?:двум|трем|четырем|пяти|шести|семи|восьми|девяти)стам",
    "(?:двумя|тремя|четырьмя|пятью|шестью|семью|восемью|восьмью|девятью)стами",
    "тысяч(?:а|и|у|е|ей|ью|ам|ами|ах)?|тыс|тыщ\\p{L}*",
    "(?:миллион|миллиард|триллион)\\p{L}*|млн|млрд",
    "сот(?:ня|ни|не|ню|ней|ен|ням|нями|нях)",
    "десят(?:ок|ка|ку|ком|ке|ки|ков|кам|ками|ках)",
    "дюжин\\p{L}*",
    "(?:дво|тро)(?:е|их|им|ими)",
    "четвер(?:о|ых|ым|ыми)",
    "(?:пят|шест|сем|восьм|девят|десят)(?:еро|ерых|ерым|ерыми)",
    "в(?:двое|трое|четверо|пятеро|шестеро|семеро|десятеро|двойне|тройне|двоем|троем|четвером)",
    "(?:дв|тр)ажды|четырежды",
    "(?:#{@compound_prefix})(?:кратн|дневн|дневк|недельн|месячн|годичн|летн|суточн|часов|процентн|разов|штучн|тысячн)\\p{L}*",
    "полтор(?:а|ы|аста)|полутор\\p{L}*",
    "\\p{L}*половин\\p{L}*",
    "пол(?:недели|месяца|года|партии|заказа|запаса)",
    "трет(?:ь|ью|и|ей|ям|ями|ях)",
    "четверт(?:ь|и|ью|ей|ям|ями|ях)",
    "третий|треть(?:я|е|и|его|ему|им|ем|ей|ими|их)",
    "(?:четверт|пят|шест|седьм|восьм|девят|десят|#{@teens}|двадцат|тридцат|пятидесят|шестидесят|семидесят|восьмидесят|девяност|сот|тысячн)#{@adjective_ending}",
    "сороков#{@adjective_ending}",
    "(?:#{@units})сот#{@adjective_ending}",
    "(?:перв|втор)(?:ое|ого|ому|ым|ом)\\s+(?:#{@months}|числа)"
  ]

  @digit_pattern "[\\p{N}%‰‱％﹪٪]"

  @shift "(?:сдвин(?:ьте|уть|ем)|сдвига(?:ть|йте)|сдвиг|приблиз(?:ить|ьте|им|ите))"
  @keep "(?:остав(?:ить|ьте|ляйте|лять|ляем|им)|сохран(?:ить|ите|яйте|ять))"

  @move_advice [
    "(?<!\\p{L})ускор(?:ить|ьте|ите|яйте|ять|яем|им)(?!\\p{L})",
    "(?<!\\p{L})ускорени\\p{L}*.*(?:поставк|поставщик|парти|заказ|доставк|отгрузк)",
    "(?:поставк|поставщик|парти|заказ|доставк|отгрузк).*(?<!\\p{L})ускорени",
    "(?<!\\p{L})перен(?:ести|есите|есем|осить|осите|осим|оси|оса|осу|осом|осе|ос)(?!\\p{L})",
    "(?<!\\p{L})досрочн",
    "(?<!\\p{L})ранн(?:юю|яя|ей|ие|ими|им|их)\\s+(?:постав(?:к|ок)|достав(?:к|ок)|отгруз(?:к|ок))",
    "(?<!\\p{L})ускоренн\\p{L}*.*(?:поставк|доставк|отгрузк)",
    "(?<!\\p{L})(?:получ(?:ить|ите|им|аем|ать|айте)|достав(?:ить|ьте|им|лять|ляйте)|привез(?:ти|ите|ем)|привоз(?:ить|ите)|отгруз(?:ить|ите)|запрос(?:ить|ите)|забра(?:ть)|забер(?:ите|ем))(?!\\p{L}).*(?<!\\p{L})(?:по)?раньше(?!\\p{L})",
    "(?<!\\p{L})(?:по)?раньше(?!\\p{L}).*(?<!\\p{L})(?:получ(?:ить|ите|им|аем|ать|айте)|достав(?:ить|ьте|им|лять|ляйте)|привез(?:ти|ите|ем)|привоз(?:ить|ите)|отгруз(?:ить|ите)|запрос(?:ить|ите))(?!\\p{L})",
    "(?<!\\p{L})#{@shift}(?!\\p{L}).*(?:поставк|парти|заказ|доставк|срок)",
    "(?:поставк|парти|заказ|доставк|срок)\\p{L}*.*(?<!\\p{L})#{@shift}(?!\\p{L})",
    "(?<!\\p{L})потороп(?:ить|ите)(?!\\p{L})"
  ]

  @keep_advice [
    "(?<!\\p{L})#{@keep}(?:\\s+(?!(?:после|до|при|из|от|перед)(?!\\p{L}))[\\p{L}-]+){0,3}?\\s+(?:заказ|поставк|парти)",
    "(?<!получения )(?<!после )(?<!\\p{L})(?:заказ|поставк|парти)\\p{L}*(?:\\s+[\\p{L}-]+){0,2}?\\s+(?:#{@keep}(?!\\p{L})|без изменени)",
    "(?<!\\p{L})не\\s+(?:меняйте|менять|изменяйте|изменять)(?!\\p{L}).*(?:заказ|поставк|парти)"
  ]

  @negation "(?<!\\p{L})(?:не\\s+(?:нужн\\p{L}*|надо|(?:по)?требу\\p{L}*|следует|стоит|придется|имеет смысла|советую|рекоменду\\p{L}*|планир\\p{L}*)(?!\\p{L})(?!\\s+(?:откладыв|медли|тянуть|затягив|ждать))|не\\s+(?:уточн|ускор|перенос|перенес|получ|достав|привез|привоз|проси|запрашивай|торопи|спеши|сдвиг|сдвин|остав|сохран)\\p{L}*|нечего|незачем|ни к чему|нет\\s+(?:необходимости|смысла|нужды|причин|причины|оснований|повода)|без\\s+(?:ускорени|перенос|досрочн|ранн)\\p{L}*)"

  @sales_context "(?:продаж|спрос|оборач|реализац)"
  @order_context "(?:поставк|поставщик|парти|заказ|доставк|отгрузк)"

  def validate(%{"products" => entries}, payload, ids) when is_list(entries) do
    {accepted, rejected} =
      payload["products"]
      |> Enum.filter(&(&1["id"] in ids))
      |> Enum.reduce({%{}, []}, fn product, {accepted, rejected} ->
        case check_product(entries, product) do
          {:ok, result} -> {Map.put(accepted, product["id"], result), rejected}
          {:error, detail} -> {accepted, [detail | rejected]}
        end
      end)

    {:ok, accepted, Enum.reverse(rejected)}
  end

  def validate(%{}, _payload, _ids),
    do: {:error, %{stage: :structure, code: :invalid_products, field: :products}}

  def validate(_response, _payload, _ids),
    do: {:error, %{stage: :structure, code: :invalid_response, field: :response}}

  def number?(text) do
    normalized = normalize(text)

    matches?(@digit_pattern, normalized) or
      matches?(
        "(?<![\\p{L}])(?<!в-)(?:#{Enum.join(@numeral_words, "|")})(?![\\p{L}])",
        normalized
      )
  end

  defp check_product(entries, product) do
    case Enum.filter(entries, &(is_map(&1) and &1["id"] == product["id"])) do
      [entry] -> check_entry(entry, product)
      [] -> reject(product, :structure, :missing_product, :products)
      _duplicates -> reject(product, :structure, :duplicate_product, :products)
    end
  end

  defp check_entry(entry, product) do
    deficit? = product["forecast"]["selected"]["deficit"] > 0
    fields = [:basis, :action, :changes] ++ if(deficit?, do: [:summary_comment], else: [])

    with :ok <- check_equal(entry, product, :verdict, verdict(product)),
         :ok <- check_equal(entry, product, :action_kind, action_kind(product)),
         {:ok, texts} <- check_texts(entry, product, fields),
         :ok <- check_numbers(texts, product),
         :ok <- check_advice(texts, product) do
      {:ok,
       %{
         "verdict" => entry["verdict"],
         "action_kind" => entry["action_kind"],
         "basis" => texts[:basis],
         "action" => texts[:action],
         "changes" => texts[:changes],
         "summary_comment" => texts[:summary_comment]
       }}
    end
  end

  defp verdict(product) do
    if product["forecast"]["selected"]["deficit"] > 0, do: @risk_verdict, else: @no_risk_verdict
  end

  defp action_kind(product) do
    selected = product["forecast"]["selected"]

    cond do
      selected["deficit"] > 0 -> "expedite"
      selected["leftover"] > 0 and product["purchases"]["order_in_transit"] > 0 -> "keep"
      true -> "watch"
    end
  end

  defp check_equal(entry, product, field, expected) do
    case Map.fetch(entry, Atom.to_string(field)) do
      {:ok, ^expected} -> :ok
      {:ok, _other} -> reject(product, :forecast, :field_mismatch, field)
      :error -> reject(product, :structure, :missing_field, field)
    end
  end

  defp check_texts(entry, product, fields) do
    Enum.reduce_while(fields, {:ok, %{}}, fn field, {:ok, texts} ->
      case check_text(entry, product, field) do
        {:ok, text} -> {:cont, {:ok, Map.put(texts, field, text)}}
        error -> {:halt, error}
      end
    end)
  end

  defp check_text(entry, product, field) do
    case Map.fetch(entry, Atom.to_string(field)) do
      {:ok, text} when is_binary(text) ->
        if String.trim(text) == "",
          do: reject(product, :structure, :empty_field, field),
          else: {:ok, text}

      {:ok, _other} ->
        reject(product, :structure, :invalid_field_type, field)

      :error ->
        reject(product, :structure, :missing_field, field)
    end
  end

  defp check_numbers(texts, product) do
    case Enum.find(texts, fn {_field, text} -> number?(text) end) do
      nil -> :ok
      {field, _text} -> reject(product, :validation, :number_in_text, field)
    end
  end

  defp check_advice(texts, product) do
    deficit? = product["forecast"]["selected"]["deficit"] > 0
    complete? = product["purchases"]["order_in_transit"] == 0

    cond do
      complete? and advises?(texts.action, @move_advice ++ @keep_advice) ->
        reject(product, :validation, :order_advice, :action)

      complete? and advises?(texts.changes, @move_advice ++ @keep_advice) ->
        reject(product, :validation, :order_advice, :changes)

      not deficit? and advises?(texts.action, @move_advice) ->
        reject(product, :validation, :order_advice, :action)

      true ->
        :ok
    end
  end

  defp advises?(text, patterns) do
    text
    |> normalize()
    |> String.split(~r/[.!?;:,\n]|\s(?:но|а|зато)\s/u, trim: true)
    |> Enum.any?(fn clause ->
      not matches?(@negation, clause) and not sales_only?(clause) and
        Enum.any?(patterns, &matches?(&1, clause))
    end)
  end

  defp sales_only?(clause),
    do: matches?(@sales_context, clause) and not matches?(@order_context, clause)

  defp normalize(text) do
    text
    |> String.normalize(:nfc)
    |> String.replace(~r/[\p{Mn}\p{Cf}]/u, "")
    |> String.downcase()
    |> String.replace("ё", "е")
  end

  defp matches?(pattern, text), do: Regex.match?(Regex.compile!(pattern, "u"), text)

  defp reject(product, stage, code, field),
    do: {:error, %{stage: stage, code: code, product_id: product["id"], field: field}}
end
