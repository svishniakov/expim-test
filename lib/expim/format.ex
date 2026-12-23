defmodule Expim.Format do
  @moduledoc false

  def int(value) when is_integer(value) do
    sign = if value < 0, do: "-", else: ""
    digits = value |> abs() |> Integer.to_string()
    sign <> group_digits(digits)
  end

  def num(value) when is_integer(value), do: int(value)

  def num(value) when is_float(value) do
    rounded = Float.round(value, 2)

    cond do
      rounded == trunc(rounded) ->
        int(trunc(rounded))

      true ->
        text =
          rounded
          |> :erlang.float_to_binary(decimals: 2)
          |> String.trim_trailing("0")
          |> String.trim_trailing(".")
          |> String.replace(".", ",")

        insert_group_spaces(text)
    end
  end

  def pct(previous, current) when is_number(previous) and previous > 0 do
    rounded = Float.round((current / previous - 1) * 100, 1)

    cond do
      rounded == 0.0 -> "0%"
      rounded > 0 -> "+" <> num(rounded) <> "%"
      true -> num(rounded) <> "%"
    end
  end

  @months ~w(января февраля марта апреля мая июня июля августа сентября октября ноября декабря)

  @doc "Money for screens. Non-breaking spaces keep the number on one line."
  def rub(value), do: unbreakable(num(value) <> " ₽")

  @doc "Units for screens. Non-breaking spaces keep the number on one line."
  def qty(value), do: unbreakable(num(value) <> " шт.")

  defp unbreakable(text), do: String.replace(text, " ", "\u00a0")

  def plural(count, one, few, many) do
    cond do
      rem(count, 100) in 11..14 -> many
      rem(count, 10) == 1 -> one
      rem(count, 10) in 2..4 -> few
      true -> many
    end
  end

  @doc "22 декабря"
  def day_month(offset) do
    date = date_from_offset(offset)
    "#{date.day} #{month_name(date)}"
  end

  @doc "22 дек"
  def day_month_short(offset) do
    date = date_from_offset(offset)
    "#{date.day} #{String.slice(month_name(date), 0, 3)}"
  end

  @doc "9–22 декабря, 23 ноября – 22 декабря"
  def day_range(from, to) do
    first = date_from_offset(from)
    last = date_from_offset(to)

    if first.month == last.month,
      do: "#{first.day}–#{day_month(to)}",
      else: "#{day_month(from)} – #{day_month(to)}"
  end

  defp month_name(date), do: Enum.at(@months, date.month - 1)

  def short_date(%Date{} = date) do
    Calendar.strftime(date, "%d.%m")
  end

  def date_from_offset(offset) when is_integer(offset) do
    Date.add(~D[2026-10-28], offset)
  end

  defp group_digits(digits) do
    digits
    |> String.graphemes()
    |> Enum.reverse()
    |> Enum.chunk_every(3)
    |> Enum.map(fn chunk -> chunk |> Enum.reverse() |> Enum.join() end)
    |> Enum.reverse()
    |> Enum.join(" ")
  end

  defp insert_group_spaces(text) do
    case String.split(text, ",", parts: 2) do
      [integer] -> group_digits(integer)
      [integer, fraction] -> group_digits(integer) <> "," <> fraction
    end
  end
end
