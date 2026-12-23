defmodule Expim.Clock do
  @moduledoc false

  @moscow_offset_seconds 3 * 3600

  def now, do: DateTime.utc_now()

  def moscow(utc) when not is_nil(utc) do
    DateTime.add(utc, @moscow_offset_seconds, :second)
  end

  def format_datetime(utc) when not is_nil(utc) do
    Calendar.strftime(moscow(utc), "%d.%m.%Y в %H:%M")
  end

  def format_journal(utc) when not is_nil(utc) do
    Calendar.strftime(moscow(utc), "%d.%m.%Y, %H:%M")
  end
end
