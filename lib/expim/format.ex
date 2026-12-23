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

  def signed_int(value) when is_integer(value) do
    if value > 0, do: "+" <> int(value), else: int(value)
  end

  def duration(days) when is_number(days) and days > 0 do
    value = days * 1.0
    rounded = Float.round(value, 2)
    integer = Float.round(value, 6) == trunc(Float.round(value, 6))

    form =
      if not integer do
        "дня"
      else
        n = trunc(Float.round(value, 6))
        rem100 = rem(n, 100)
        rem10 = rem(n, 10)

        cond do
          rem100 in 11..14 -> "дней"
          rem10 == 1 -> "день"
          rem10 in 2..4 -> "дня"
          true -> "дней"
        end
      end

    num(rounded) <> " " <> form
  end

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
