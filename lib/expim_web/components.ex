defmodule ExpimWeb.Components do
  use Phoenix.Component

  alias Expim.{Clock, Forecast, Format}

  @icon_paths %{
    restore: "M3 11a9 9 0 1 1 3 8M3 4v7h7",
    exit: "M10 4H4v16h6M9 12h12m-5-5 5 5-5 5",
    next: "m9 6 6 6-6 6",
    arrow: "M4 12h16m-6-6 6 6-6 6",
    log: "M5 3h14v18H5zM9 8h6m-6 4h6m-6 4h3",
    box: "m3 7 9-5 9 5v10l-9 5-9-5zM3 7l9 5 9-5m-9 5v10M7.5 4.5l9 5",
    check: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0M8 12l3 3 5-6",
    warn: "M12 3 2 21h20L12 3Zm0 6v5m0 3v.2",
    time: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0M12 7v5l3 2"
  }

  def icon(assigns) do
    assigns = assign(assigns, :path, Map.get(@icon_paths, assigns.name, ""))

    ~H"""
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.7"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
    >
      <path d={@path} />
    </svg>
    """
  end

  def brand(assigns) do
    ~H"""
    <div class="brand">
      <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true">
        <path fill="#ef5b24" d="M5 2h19l-3 5H2zm-2 8h16l-3 4H0zm2 7h17l-3 5H2z" />
      </svg>
      <b>EXPIM</b> Control
    </div>
    """
  end

  def bottle(assigns) do
    ~H"""
    <svg width="24" height="28" viewBox="0 0 24 28" aria-hidden="true">
      <rect x="7" y="2" width="10" height="6" rx="1.4" fill="#26262a" />
      <rect x="4" y="8" width="16" height="18" rx="3" fill={@product.color} stroke="#1112" />
      <path d="M6 11v11" stroke="#fff" opacity=".38" stroke-width="1.4" />
      <rect x="7" y="13" width="10" height="8" rx=".7" fill="#fffdf8" />
      <path d="M9 16h6m-5 2h4" stroke="#333" stroke-width=".8" />
    </svg>
    """
  end

  def header(assigns) do
    ~H"""
    <header class="top">
      <div class="bar">
        <div class="row">
          <.brand />
          <div class="meta">
            <span class="badge warning">Демоданные</span>На начало 23.12.2026
          </div>
        </div>
        <div class="row">
          <%= if @settings do %>
            <.link patch={@return_to} class="btn" id="back">Вернуться к аналитике</.link>
          <% else %>
            <.link patch="/settings" class="btn" id="settings">Настройки ИИ-аналитика</.link>
            <button
              :if={@show_restore}
              type="button"
              class="btn ghost"
              id="restore"
              phx-click="open_reset"
            >
              <.icon name={:restore} />Восстановить демоданные
            </button>
          <% end %>
          <button type="button" class="btn ghost" id="exit" phx-click="logout">
            <.icon name={:exit} />Выйти
          </button>
        </div>
      </div>
    </header>
    """
  end

  def pair(assigns) do
    assigns = assign_new(assigns, :total, fn -> false end)

    ~H"""
    <div class={["pair", @total && "total"]}>
      <span>{@label}</span>
      <b>{@value}</b>
    </div>
    """
  end

  def plot_svg(assigns) do
    assigns = assign(assigns, :plot, plot_data(assigns.product, assigns.day))

    ~H"""
    <svg viewBox="0 0 640 192" aria-hidden="true">
      <g :for={tick <- @plot.ticks}>
        <path stroke="#e1e3e7" d={"M32 #{tick.y}H620"} />
        <text x="24" y={tick.label_y} text-anchor="end" font-size="11" fill="#60636d">
          {tick.value}
        </text>
      </g>
      <text
        :for={label <- @plot.dates}
        x={label.x}
        y={label.y}
        text-anchor="middle"
        font-size="11"
        fill="#60636d"
      >
        {label.text}
      </text>
      <polyline stroke="#d84a10" stroke-width="2.6" fill="none" points={@plot.current_line} />
      <polyline
        stroke="#495878"
        stroke-width="2"
        stroke-dasharray="5 4"
        fill="none"
        points={@plot.prev_line}
      />
      <path d={"M#{@plot.vertical_x} 8V147"} stroke="#828792" stroke-dasharray="3 3" />
      <circle
        :for={point <- @plot.current_points}
        cx={point.cx}
        cy={point.cy}
        r={point.r}
        fill="#d84a10"
      />
      <circle
        cx={@plot.selected_prev.cx}
        cy={@plot.selected_prev.cy}
        r="3"
        fill="#495878"
      />
      <text
        :for={label <- @plot.week_labels}
        x={label.x}
        y={label.y}
        text-anchor="middle"
        font-size="11"
        fill="#60636d"
      >
        {label.text}
      </text>
      <text
        :if={@plot.promo_label}
        x={@plot.promo_label.x}
        y={@plot.promo_label.y}
        text-anchor="end"
        font-size="11"
        fill="#60636d"
      >
        {@plot.promo_label.text}
      </text>
    </svg>
    """
  end

  def sales_section(assigns) do
    assigns =
      assigns
      |> assign(:readout, Forecast.readout_day(assigns.product, assigns.day))
      |> assign(:plot, plot_data(assigns.product, assigns.day))

    ~H"""
    <section class="block panel daily">
      <div>
        <h3>Продажи по дням <span class="muted">шт.</span></h3>
        <div class="legend">
          <span>С 25.11 по 22.12</span>
          <span>С 28.10 по 24.11</span>
        </div>
        <form id="day-form" phx-change="set_day" class="plot">
          <.plot_svg product={@product} day={@day} />
          <input
            type="range"
            name="day"
            min="0"
            max="27"
            value={@day}
            aria-label="День на графике"
            aria-describedby="day"
          />
        </form>
        <div id="day" class="readout" aria-live="polite">
          <div>
            <b>{@readout.current_date}</b>
            · Ozon {@readout.current.ozon} · Wildberries {@readout.current.wildberries} · Всего
            <strong>{@readout.current.total}</strong>
          </div>
          <div>
            <b>{@readout.previous_date}</b>
            · Ozon {@readout.previous.ozon} · Wildberries {@readout.previous.wildberries} · Всего
            <strong>{@readout.previous.total}</strong>
          </div>
        </div>
        <p :if={@product.sale_day != nil} class="promo">
          Весь прирост за период пришёлся на один день
        </p>
      </div>
      <div>
        <table class="data-table">
          <thead>
            <tr>
              <th scope="col">Площадка</th>
              <th scope="col">С 28.10 по 24.11, шт.</th>
              <th scope="col">С 25.11 по 22.12, шт.</th>
              <th scope="col">Изменение</th>
              <th scope="col">Среднее за день, было / стало</th>
              <th scope="col">Типичный день сейчас</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={row <- @product.stats.rows}>
              <td data-label="Площадка">{row.name}</td>
              <td data-label="С 28.10 по 24.11, шт.">{Format.int(row.previous)}</td>
              <td data-label="С 25.11 по 22.12, шт.">{Format.int(row.current)}</td>
              <td data-label="Изменение">{change_cell(row)}</td>
              <td data-label="Среднее за день, было / стало">
                {Format.num(row.avg_previous)} / {Format.num(row.avg_current)}
              </td>
              <td data-label="Типичный день сейчас">{Format.num(row.typical)}</td>
            </tr>
          </tbody>
        </table>
        <p class="muted">
          Типичный день показывает медиану за 28 дней. Половину дней продажи были не выше этого значения, половину не ниже.
        </p>
      </div>
    </section>
    """
  end

  def forecast_section(assigns) do
    has_deficit = Enum.any?(assigns.product.scenarios, &(&1.deficit > 0))

    assigns =
      assign(
        assigns,
        :row_header,
        if(has_deficit, do: "Срок и количество", else: "Остаток к поставке")
      )

    ~H"""
    <div class="forecast" data-period="Прогноз до 07.01">
      <table class="data-table">
        <thead>
          <tr>
            <th scope="col">Прогноз до 07.01</th>
            <th scope="col">С 23 по 31 декабря</th>
            <th scope="col">С 1 по 6 января</th>
            <th scope="col">Спрос</th>
            <th scope="col">{@row_header}</th>
            <th scope="col">Доход под риском</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={scenario <- @product.scenarios}>
            <td data-label="Прогноз до 07.01">{scenario.label}</td>
            <td data-label="С 23 по 31 декабря">{scenario.dec_rate} шт./день</td>
            <td data-label="С 1 по 6 января">{scenario.jan_rate} шт./день</td>
            <td data-label="Спрос">{Format.int(scenario.demand)} шт.</td>
            <td data-label={@row_header}>
              <span :if={scenario.deficit > 0} class="warn">
                {scenario_cell(scenario, @product, @status)}
              </span>
              <span :if={scenario.deficit == 0}>
                {scenario_cell(scenario, @product, @status)}
              </span>
            </td>
            <td data-label="Доход под риском">{Format.int(scenario.risk)} ₽</td>
          </tr>
        </tbody>
      </table>
      <p class="muted">
        Столько можно недополучить, если прогноз сбудется. Убыток ещё не возник.
      </p>
      <p><b>Прошлый сезон</b> · {@product.past_season}</p>
      <p :if={@product.id == "white_musk" and @product.stock == 120}>
        На утро 25.12 после двух дней по 50 шт. останется 20 шт. из нужных 50.
      </p>
    </div>
    """
  end

  def purchases_section(assigns) do
    assigns =
      assigns
      |> assign(:in_caption, in_caption?(assigns.product, assigns.latest_receipt, assigns.status))
      |> assign(:duration, Format.duration(assigns.product.stock / assigns.product.typical))

    ~H"""
    <section class="panel block">
      <h3><.icon name={:box} />Закупки и поступления</h3>
      <.pair label="На утро 25.11" value={"#{Format.int(@product.opening)} шт."} />
      <.pair
        label={"Заказ от #{@product.received_order_date} · Принято #{@product.received_date}"}
        value={"+#{Format.int(@product.received)} шт."}
      />
      <.pair
        label="Продано по 22.12"
        value={"−#{Format.int(@product.stats.current_total)} шт."}
      />
      <%= if @product.stock != @product.base_stock do %>
        <.pair label="На утро 23.12" value={"#{Format.int(@product.base_stock)} шт."} />
        <.pair
          :if={@product.receipts_count > 1}
          label="Внеплановая приёмка"
          value={"+#{Format.int(@product.extra_receipts)} шт."}
        />
      <% end %>
      <%= if @in_caption do %>
        <.pair label="При типичном спросе" value={@duration} total />
      <% else %>
        <.pair
          label="На складе"
          value={"#{Format.int(@product.stock)} шт. · #{@duration}"}
          total
        />
      <% end %>
      <.pair label="Маржа с единицы" value={"#{Format.int(@product.margin)} ₽"} />
      <.pair
        label={"Заказ от #{@product.transit_order_date} · В пути"}
        value={"#{Format.int(@product.transit)} шт."}
        total
      />
      <.pair label="Плановая поставка" value="Утром 07.01.2027" />
    </section>
    """
  end

  def last_analysis_panel(assigns) do
    assigns =
      assigns
      |> assign(
        :stocks,
        if(assigns.analysis, do: Expim.Analysis.stocks(assigns.analysis), else: %{})
      )
      |> assign(
        :actual?,
        assigns.analysis != nil and assigns.analysis.state_key == assigns.snapshot.state_key
      )

    ~H"""
    <section class="panel block" id="last">
      <h2>
        Последний анализ <span :if={@analysis && @actual?} class="badge status">Актуален</span>
        <span :if={@analysis && !@actual?} class="badge warning">Устарел</span>
      </h2>
      <%= if @analysis do %>
        <p class="snapshot">
          Подготовлен · {Clock.format_datetime(@analysis.completed_at)} по Москве
        </p>
        <p class="muted">Срез · 23.12.2026</p>
        <.pair
          :for={product <- @snapshot.products}
          label={product.name}
          value={"#{Format.int(Map.get(@stocks, product.id, 0))} шт."}
        />
      <% else %>
        <div class="notice">Готового анализа пока нет</div>
      <% end %>
    </section>
    """
  end

  def status_notice(assigns) do
    ~H"""
    <div class={["notice", @kind == :error && "error"]}>
      <.icon name={if @kind == :error, do: :warn, else: :time} />
      {@text}
    </div>
    """
  end

  defp change_cell(row) do
    units =
      cond do
        row.change_units > 0 -> "+" <> Format.int(row.change_units)
        true -> Format.int(row.change_units)
      end

    "#{units} (#{row.change_pct})"
  end

  defp scenario_cell(scenario, product, status) do
    cond do
      scenario.deficit > 0 and scenario.id == product.selected.id and status == :ready ->
        "#{Format.int(scenario.deficit)} шт. до начала продаж #{scenario.first_shortage}"

      scenario.deficit > 0 ->
        "Дефицит #{Format.int(scenario.deficit)} шт. · #{scenario.first_shortage}"

      true ->
        "Останется #{Format.int(scenario.leftover)} шт."
    end
  end

  defp in_caption?(product, latest_receipt, status) do
    latest_receipt != nil and latest_receipt.product_id == product.id and
      status in [:ready, :updating]
  end

  defp plot_data(product, day) do
    ticks =
      cond do
        product.weeks != nil -> [30, 35, 40, 45]
        product.season != nil -> [0, 20, 40, 60, 80, 100]
        true -> [0, 5, 10, 15, 20]
      end

    values = Enum.map(product.stats.daily, fn {ozon, wb} -> ozon + wb end)
    prev_base = elem(product.previous, 0) + elem(product.previous, 1)
    min_tick = hd(ticks)
    max_tick = List.last(ticks)

    x = fn i -> 32 + (640 - 52) * i / 27 end
    y = fn value -> 142 - 124 * (value - min_tick) / (max_tick - min_tick) end

    points = fn series ->
      Enum.map_join(0..27, " ", fn i ->
        "#{fmt(x.(i))},#{fmt(y.(Enum.at(series, i)))}"
      end)
    end

    date_ticks = [0, 6, 13, 20, 27]

    %{
      ticks:
        Enum.map(ticks, fn value ->
          %{value: value, y: fmt(y.(value)), label_y: fmt(y.(value) + 4)}
        end),
      dates:
        Enum.flat_map(date_ticks, fn i ->
          [
            %{
              x: fmt(x.(i)),
              y: "164",
              text: Format.short_date(Format.date_from_offset(i + 28))
            },
            %{x: fmt(x.(i)), y: "181", text: Format.short_date(Format.date_from_offset(i))}
          ]
        end),
      current_line: points.(values),
      prev_line: points.(Enum.map(0..27, fn _ -> prev_base end)),
      vertical_x: fmt(x.(day)),
      current_points:
        Enum.map(0..27, fn i ->
          %{
            cx: fmt(x.(i)),
            cy: fmt(y.(Enum.at(values, i))),
            r: if(i == day, do: "4.5", else: "2")
          }
        end),
      selected_prev: %{cx: fmt(x.(day)), cy: fmt(y.(prev_base))},
      week_labels:
        if(product.weeks) do
          product.weeks
          |> Enum.with_index()
          |> Enum.map(fn {value, idx} ->
            %{x: fmt(x.(idx * 7 + 3)), y: fmt(y.(value) - 8), text: to_string(value)}
          end)
        else
          []
        end,
      promo_label:
        if(product.sale_day != nil) do
          %{x: fmt(x.(27) - 12), y: "21", text: "22.12 · Разовая акция"}
        else
          nil
        end
    }
  end

  defp fmt(value) when is_float(value) do
    value
    |> Float.round(2)
    |> :erlang.float_to_binary(decimals: 2)
    |> String.trim_trailing("0")
    |> String.trim_trailing(".")
  end

  defp fmt(value), do: to_string(value)
end
