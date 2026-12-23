defmodule ExpimWeb.Components do
  use Phoenix.Component

  alias Expim.{Clock, Forecast, Format, Sales}
  alias Phoenix.LiveView.JS

  @icon_paths %{
    restore: "M3 11a9 9 0 1 1 3 8M3 4v7h7",
    exit: "M10 4H4v16h6M9 12h12m-5-5 5 5-5 5",
    next: "m9 6 6 6-6 6",
    arrow: "M4 12h16m-6-6 6 6-6 6",
    log: "M5 3h14v18H5zM9 8h6m-6 4h6m-6 4h3",
    box: "m3 7 9-5 9 5v10l-9 5-9-5zM3 7l9 5 9-5m-9 5v10M7.5 4.5l9 5",
    check: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0M8 12l3 3 5-6",
    warn: "M12 3 2 21h20L12 3Zm0 6v5m0 3v.2",
    time: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0M12 7v5l3 2",
    calendar:
      "M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2ZM3 10h18M8 3v4m8-4v4",
    info: "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 11v5m0-9v.3",
    spark:
      "M10 3c1.4 6.5 2.5 7.6 9 9-6.5 1.4-7.6 2.5-9 9-1.4-6.5-2.5-7.6-9-9 6.5-1.4 7.6-2.5 9-9ZM19 2v5m-2.5-2.5h5",
    calc:
      "M6 2h12a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2ZM8 6h8v3H8zM8 13h.1m3.9 0h.1m3.9 0h.1M8 17h.1m3.9 0h.1m3.9 0h.1",
    tag: "M3 3h8l10 10-8 8L3 11zM8 8a1 1 0 1 1-2 0 1 1 0 1 1 2 0",
    close: "M6 6l12 12M6 18 18 6",
    back: "M20 12H4m6-6-6 6 6 6",
    down: "m6 9 6 6 6-6",
    bars: "M4 20V9h3v11H4Zm7 0V4h3v16h-3Zm7 0v-8h3v8h-3Z",
    book: "M4 5.5A2.5 2.5 0 0 1 6.5 3H20v18H6.5A2.5 2.5 0 0 1 4 18.5v-13ZM8 7h8M8 11h8M8 15h5"
  }

  @demo_date ~D[2026-10-28]

  def icon(assigns) do
    assigns = assign(assigns, :path, Map.fetch!(@icon_paths, assigns.name))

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
    <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true">
      <path fill="#ef5b24" d="M5 2h19l-3 5H2zm-2 8h16l-3 4H0zm2 7h17l-3 5H2z" />
    </svg>
    <span><b>EXPIM</b> Control</span>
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

  def line(assigns) do
    assigns = assign_new(assigns, :class, fn -> nil end)

    ~H"""
    <div class={["line", @class]}>
      <span>{@label}</span>
      <b>{@value}</b>
    </div>
    """
  end

  def app_header(assigns) do
    assigns = assign_new(assigns, :onboarding_open, fn -> false end)

    ~H"""
    <header class={["top", @onboarding_open && "onboarding-active"]}>
      <div class="shell mast">
        <div class="identity">
          <.link patch="/summary" class="brand" id="brand" aria-label="EXPIM Control, к сводке">
            <.brand />
          </.link>
          <span class="demo">Демо · 23 декабря 2026</span>
        </div>
        <div class="quick">
          <a
            href="/guide"
            target="_blank"
            rel="noopener"
            class={["btn guide-btn", @onboarding_open && "guide-spotlight"]}
            id="guide"
          >
            <.icon name={:book} />О решении
          </a>
          <button type="button" class="btn ghost" id="help" phx-click="open" phx-value-dialog="help">
            <.icon name={:info} />Как считаем
          </button>
          <.link
            patch="/settings"
            class="btn ghost"
            id="settings"
            data-state={@analyst.phase}
            title={"ИИ-аналитик: " <> @analyst.short}
          >
            <span class="nav-mark"><.analyst_mark phase={@analyst.phase} /></span>ИИ-аналитик
            <span class="sr-only">, {@analyst.short}</span>
          </.link>
          <button type="button" class="btn" id="restore" phx-click="open" phx-value-dialog="reset">
            <.icon name={:restore} />Сбросить демо
          </button>
          <button type="button" class="btn ghost" id="exit" phx-click="logout">
            <.icon name={:exit} />Выйти
          </button>
        </div>
      </div>
    </header>
    """
  end

  def analyst_mark(%{phase: phase} = assigns) when phase in [:waiting, :checking] do
    ~H"""
    <i class="analyst-spin" aria-hidden="true"></i>
    """
  end

  def analyst_mark(%{phase: :ready} = assigns) do
    ~H"""
    <.icon name={:spark} />
    """
  end

  def analyst_mark(assigns) do
    ~H"""
    <.icon name={:warn} />
    """
  end

  def range_picker(assigns) do
    ~H"""
    <div class="range" role="group" aria-label="Период продаж">
      <button
        :for={days <- Sales.periods()}
        type="button"
        id={"period-#{days}"}
        phx-click="set_period"
        phx-value-period={days}
        aria-pressed={to_string(days == @period)}
      >
        {days} дней
      </button>
    </div>
    """
  end

  def totals(assigns) do
    now = Sales.period_total(assigns.products, assigns.period)
    last = Sales.previous_last_day(assigns.period)
    before = Sales.period_total(assigns.products, assigns.period, last)

    assigns = assign(assigns, now: now, before: before, before_last: last)

    ~H"""
    <section
      class="panel totals"
      aria-label="Сколько осталось после продажи"
    >
      <div class="equation">
        <div>
          <span>Продали на</span>
          <strong id="total-sales">{Format.rub(@now.sales)}</strong>
          <small>
            {Format.qty(@now.units)} · {Format.pct(@before.units, @now.units)} к прошлому периоду
          </small>
        </div>
        <span class="op" aria-hidden="true">−</span>
        <div>
          <span>Затраты на продажи</span>
          <strong id="total-cost">{Format.rub(@now.cost)}</strong>
          <small>Закупка, комиссии и доставка</small>
        </div>
        <span class="op" aria-hidden="true">=</span>
        <div class="net">
          <span>Осталось с продаж</span>
          <strong id="total-keep">{Format.rub(@now.keep)}</strong>
          <small>До налогов и постоянных расходов</small>
        </div>
      </div>
      <div class="eq-footer">
        <span id="total-before">
          С {Format.day_month(@before_last - @period + 1)} по {Format.day_month(@before_last)} осталось {Format.rub(
            @before.keep
          )}
          <b class={@now.keep >= @before.keep && "gain"}>· {versus(@now.keep, @before.keep)}</b>
        </span>
        <button
          type="button"
          class="text-link"
          id="breakdown"
          phx-click="open"
          phx-value-dialog="breakdown"
        >
          Посмотреть расходы <.icon name={:next} />
        </button>
      </div>
    </section>
    """
  end

  def sales_chart(assigns) do
    rows = Sales.combined_rows(assigns.products, assigns.period)
    money? = assigns.mode == "money"
    key = if money?, do: :sales, else: :units
    step = axis_step(money?, rows |> Enum.map(&Map.fetch!(&1, key)) |> Enum.max())

    assigns =
      assign(assigns,
        rows: Enum.with_index(rows),
        money?: money?,
        key: key,
        step: step,
        max: step * 4,
        ticks: tick_indexes(assigns.period)
      )

    ~H"""
    <section class="panel chart" id="chart">
      <div class="graph-header">
        <h2>По дням</h2>
        <div class="range compact" role="group" aria-label="График по дням">
          <button
            :for={{mode, label} <- [{"money", "Деньги"}, {"units", "Штуки"}]}
            type="button"
            id={"mode-#{mode}"}
            phx-click="chart_mode"
            phx-value-mode={mode}
            aria-pressed={to_string(@mode == mode)}
          >
            {label}
          </button>
        </div>
      </div>
      <div class="graph-key">
        <%= if @money? do %>
          <span class="dot cost">Затраты</span>
          <span class="dot rest">Осталось</span>
          <span class="legend-note">Весь столбик — сумма продаж в ₽</span>
        <% else %>
          <span class="dot pcs">Продано за день, шт.</span>
        <% end %>
      </div>
      <div class="chart-area">
        <div class="y-axis">
          <span :for={n <- 0..4} style={"bottom:#{n * 25}%"}>
            <span>{axis_label(n * @step, @money?)}</span>
          </span>
        </div>
        <div class="bars">
          <div
            :for={{row, index} <- @rows}
            class={["bar-slot", row.day == @cursor && "chosen"]}
            data-day={iso_day(row.day)}
          >
            <div class="stack-bars" style={"height:#{percent(Map.fetch!(row, @key), @max)}%"}>
              <%= if @money? do %>
                <span class="kept" style={"height:#{percent(row.keep, row.sales)}%"}></span>
                <span class="spent" style={"height:#{percent(row.cost, row.sales)}%"}></span>
              <% else %>
                <span class="in-units"></span>
              <% end %>
            </div>
            <span :if={index in @ticks} class="x-tick">{Format.day_month_short(row.day)}</span>
            <span class="hover-label">
              {if @money?, do: Format.rub(row.sales), else: Format.qty(row.units)}
            </span>
          </div>
        </div>
        <form id="chart-form" phx-change="chart_day" phx-submit="chart_day">
          <input
            id={"chart-input-#{@period}"}
            class="chart-input"
            type="range"
            name="day"
            min={Sales.first_day(@period)}
            max={Sales.last_day()}
            step="1"
            value={@cursor}
            phx-hook="DayPicker"
            data-hover
            aria-label="Выберите день для сравнения с предыдущим"
            aria-describedby="compare"
            aria-valuetext={chart_value_text(@products, @cursor, @money?)}
          />
        </form>
      </div>
      <.compare products={@products} day={@cursor} period={@period} />
    </section>
    """
  end

  defp compare(assigns) do
    day = assigns.day
    now = Sales.combined_day(assigns.products, day)
    before = Sales.combined_day(assigns.products, day - 1)
    promo = Enum.find(assigns.products, &(Sales.offer(&1, day).discount > 0))
    prior = Enum.find(assigns.products, &(Sales.offer(&1, day - 1).discount > 0))

    assigns = assign(assigns, now: now, before: before, promo: promo, prior: prior)

    ~H"""
    <div id="compare">
      <table class="comparison">
        <thead>
          <tr>
            <th scope="col">День</th>
            <th scope="col">Продано</th>
            <th scope="col">На сумму</th>
            <th scope="col">Затраты</th>
            <th scope="col">Осталось</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={row <- [@before, @now]}>
            <th scope="row">{Format.day_month_short(row.day)}</th>
            <td>{Format.qty(row.units)}</td>
            <td>{Format.rub(row.sales)}</td>
            <td>{Format.rub(row.cost)}</td>
            <td>{Format.rub(row.keep)}</td>
          </tr>
        </tbody>
      </table>
      <div class={["explain", @promo && "promo-info"]}>
        <%= if @promo do %>
          <.sale_story product={@promo} day={@day} period={@period} />
        <% else %>
          <.icon name={:info} />
          <div>
            <%= if @prior do %>
              {@prior.name} снова без скидки. Цена {Format.rub(@prior.price)}.
            <% else %>
              {Format.day_month(@day)} продали {Format.qty(@now.units)}
            <% end %>
            {kept_versus_yesterday(@now.keep - @before.keep)}
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  defp sale_story(assigns) do
    product = assigns.product
    offer = Sales.offer(product, assigns.day)
    row = Sales.day(product, assigns.day)
    normal = product |> Sales.rows(assigns.period) |> Sales.regular()

    assigns =
      assign(assigns, offer: offer, row: row, diff: Float.round(row.keep - normal.keep, 2))

    ~H"""
    <div class="sale-story">
      <div class="sale-intro">
        <b>{@product.name} · {Format.day_month(@day)}</b>
        <.discount_label offer={@offer} />
      </div>
      <div class="sale-copy">
        По {Format.rub(@offer.price)} продали {Format.qty(@row.units)} С каждой осталось {Format.rub(
          @offer.earned
        )}. За день осталось <b>{Format.rub(@row.keep)}</b>, {versus_regular_day(@diff)}.
        <.link
          patch={"/products/#{@product.id}?date=#{iso_day(@day)}"}
          class="in-text"
          id="open-day"
        >
          Открыть этот день
        </.link>
      </div>
    </div>
    """
  end

  defp discount_label(assigns) do
    ~H"""
    <span class="discount-label">
      <.icon name={:tag} />Скидка {Format.rub(@offer.discount)} ({Format.num(@offer.percent)}%)
    </span>
    """
  end

  def attention(assigns) do
    assigns =
      assign(
        assigns,
        :morning,
        Forecast.shortage_morning(assigns.product.selected, assigns.product.stock)
      )

    ~H"""
    <section class="panel action-card" data-item={@product.id}>
      <div class="action-kicker"><.icon name={:time} />Что сделать сегодня</div>
      <div class="product-tag"><.bottle product={@product} />{@product.name}</div>
      <h2>
        Получить {Format.qty(@product.selected.deficit)}<br />
        к утру {shortage_date(@product.selected)}
      </h2>
      <p>
        До 7 января могут купить {Format.qty(@product.selected.demand)} На складе {Format.qty(
          @product.stock
        )} В пути {Format.qty(@product.transit)}
      </p>
      <div class="loss">
        <span>Если товар закончится, можно недополучить</span>
        <strong>{Format.rub(@product.selected.risk)}</strong>
      </div>
      <div class="bottom-action">
        <.analyst_brief analyst={@analyst} field="summary_comment" missing={@missing} />
        <.link
          patch={"/products/#{@product.id}"}
          class="btn primary large"
          id={"attention-#{@product.id}"}
        >
          Посмотреть расчёт и закупку <.icon name={:arrow} />
        </.link>
      </div>
    </section>
    """
  end

  def enough(assigns) do
    ~H"""
    <section class="panel enough">
      <span class="okay-icon"><.icon name={:check} /></span>
      <h2>До 7 января товара хватит</h2>
      <.analyst_brief analyst={@analyst} field="action" missing={@missing} />
      <div class="stack-list">
        <.link :for={product <- @products} patch={"/products/#{product.id}"}>
          <.bottle product={product} />{product.name}<b>{Format.qty(product.stock)}</b>
          <.icon name={:next} />
        </.link>
      </div>
    </section>
    """
  end

  defp analyst_brief(assigns) do
    ~H"""
    <div class="smart" role="status" data-state={@analyst.phase}>
      <.analyst_mark phase={@analyst.phase} />
      <span>
        <b>ИИ-аналитик</b><br />
        <%= case @analyst.phase do %>
          <% :ready -> %>
            {@analyst.result[@field]}
          <% phase when phase in [:waiting, :checking] -> %>
            {@analyst.headline}. {@analyst.detail}
          <% _failed -> %>
            {@analyst.headline}
            <span :if={@analyst.retry_id}>Откройте товар, чтобы повторить анализ.</span>
        <% end %>
        <span :for={product <- @missing} class="smart-missing">
          <%= if @analyst.job in [:waiting, :checking] do %>
            Анализ товара «{product.name}» идёт.
          <% else %>
            Нет вывода по товару «{product.name}».
            <span :if={@analyst.retry_id}>Откройте его, чтобы повторить анализ.</span>
          <% end %>
        </span>
      </span>
    </div>
    """
  end

  def catalogue(assigns) do
    ~H"""
    <section class="catalogue">
      <div class="section-top">
        <h2>Товары</h2>
        <span class="hint" id="catalogue-summary">
          На складе {Format.qty(@totals.stock)} · {@totals.at_risk_count} из {@totals.products_count} под риском
        </span>
      </div>
      <div class="panel table-wrap">
        <table class="data-table catalog">
          <thead>
            <tr>
              <th scope="col">Товар</th>
              <th scope="col">Цена сегодня</th>
              <th scope="col">Продано</th>
              <th scope="col">Средняя цена за {@period} дней</th>
              <th scope="col">Сумма продаж</th>
              <th scope="col">Затраты</th>
              <th scope="col">Осталось с продаж</th>
              <th scope="col">На складе</th>
              <th scope="col">До 7 января</th>
            </tr>
          </thead>
          <tbody>
            <.catalogue_row :for={product <- @products} product={product} period={@period} />
          </tbody>
        </table>
      </div>
    </section>
    """
  end

  defp catalogue_row(assigns) do
    rows = Sales.rows(assigns.product, assigns.period)

    assigns =
      assign(assigns,
        sum: Sales.total(rows),
        offers: Sales.campaigns(rows),
        today: Sales.offer(assigns.product, Sales.today())
      )

    ~H"""
    <tr data-item={@product.id}>
      <td data-label="Товар">
        <.link patch={"/products/#{@product.id}"} class="product" id={"row-#{@product.id}"}>
          <.bottle product={@product} />
          <span class="name-with-sale">
            {@product.name}
            <span :if={@offers > 0} class="old-deal">
              {@offers} {Format.plural(@offers, "акция", "акции", "акций")} за {@period} дней
            </span>
          </span>
          <span class="chevron"><.icon name={:next} /></span>
        </.link>
      </td>
      <td data-label="Цена сегодня">
        <span class="price-now-cell">
          <b>{Format.rub(@today.price)}</b>
          <small :if={@offers > 0}>Без скидки</small>
        </span>
      </td>
      <td data-label="Продано">{Format.qty(@sum.units)}</td>
      <td data-label={"Средняя цена за #{@period} дней"}>{Format.rub(@sum.sales / @sum.units)}</td>
      <td data-label="Сумма продаж">{Format.rub(@sum.sales)}</td>
      <td data-label="Затраты">{Format.rub(@sum.cost)}</td>
      <td data-label="Осталось с продаж"><b>{Format.rub(@sum.keep)}</b></td>
      <td data-label="На складе">{Format.qty(@product.stock)}</td>
      <td data-label="До 7 января">
        <%= if @product.at_risk do %>
          <span class="bad">Не хватит {Format.qty(@product.selected.deficit)}</span>
        <% else %>
          <span class="ok"><.icon name={:check} />Хватит</span>
        <% end %>
      </td>
    </tr>
    """
  end

  def journal(assigns) do
    ~H"""
    <details class="panel folded log" id={@id} phx-mounted={JS.ignore_attributes("open")}>
      <summary id={@id <> "-summary"}>
        <.icon name={:log} />Журнал приёмок<span class="count">{length(@receipts)}</span>
        <.icon name={:down} />
      </summary>
      <%= if @receipts == [] do %>
        <p>Пока нет новых приёмок.</p>
      <% else %>
        <div class="log-rows">
          <div :for={receipt <- @receipts} class="log-entry">
            <time>{Clock.format_journal(receipt.inserted_at)}</time>
            <b>{@names[receipt.product_id]}</b>
            <span>{source_label(receipt.source)}</span>
            <b class="gain">+{Format.qty(receipt.qty)}</b>
          </div>
        </div>
      <% end %>
    </details>
    """
  end

  def analyst_card(assigns) do
    assigns =
      assign(assigns,
        receipt:
          assigns.latest_receipt && assigns.latest_receipt.product_id == assigns.product.id &&
            assigns.latest_receipt
      )

    ~H"""
    <section
      class="panel analyst-card"
      id="analyst-card"
      tabindex="-1"
      data-state={@analyst.phase}
      aria-label="Выводы ИИ-аналитика по товару"
    >
      <div class="ai-note">
        <div class="ai-title">
          <h2><.icon name={:spark} />Выводы ИИ-аналитика</h2>
          <span class={["ai-status", status_class(@analyst.phase)]}>
            <%= if @analyst.phase == :ready do %>
              <.icon name={:check} />Обновлено {accepted_time(@analyst.result)} МСК
            <% else %>
              <.analyst_mark phase={@analyst.phase} />{@analyst.pill}
            <% end %>
          </span>
        </div>
        <.receipt_strip :if={@receipt} product={@product} receipt={@receipt} />
        <div class="ai-results" id="analyst-result" role="status" aria-atomic="true">
          <%= case @analyst.phase do %>
            <% :ready -> %>
              <div class="ai-finding">
                <strong class={if(@product.at_risk, do: "risk-color", else: "gain")}>
                  {@analyst.result["verdict"]}
                </strong>
                <p>{@analyst.result["basis"]}</p>
              </div>
              <div class="ai-finding ai-recommend">
                <strong>{@analyst.result["action"]}</strong>
                <p class="app-calc"><b>Расчёт приложения</b> {calc_line(@product)}</p>
                <p>{@analyst.result["changes"]}</p>
              </div>
            <% phase when phase in [:waiting, :checking] -> %>
              <div :if={@analyst.receipt_product} class="ai-finding">
                <strong><.icon name={:check} /> Приёмка записана</strong>
                <p>Остаток на складе обновлён. Итоги прошлых продаж не изменились.</p>
              </div>
              <div class={["ai-finding ai-pending", !@analyst.receipt_product && "ai-wide"]}>
                <strong>{@analyst.headline}</strong>
                <p>{@analyst.detail}</p>
                <div class="analysis-segments" aria-hidden="true">
                  <i class={if(phase == :waiting, do: "active", else: "done")}></i>
                  <i class={phase == :checking && "active"}></i>
                </div>
              </div>
            <% :unconfigured -> %>
              <div class="ai-finding ai-failed">
                <strong>{@analyst.headline}</strong>
                <p :if={@analyst.partial?}>Выводы по другим товарам сохранены.</p>
              </div>
            <% _failed -> %>
              <div class="ai-finding ai-failed">
                <strong>Не удалось обновить выводы</strong>
                <p>{@analyst.headline}</p>
                <p :if={@analyst.partial?}>Выводы по другим товарам сохранены.</p>
                <p>Расчёты по остаткам доступны ниже.</p>
              </div>
          <% end %>
        </div>
      </div>
      <div class="ai-tools">
        <%= if @analyst.retry_id && !@analyst.result do %>
          <button
            type="button"
            class="btn primary"
            id="retry-analysis"
            phx-click="retry"
            phx-value-id={@analyst.retry_id}
            phx-disable-with="Отправляем…"
          >
            <.icon name={:restore} />Повторить анализ
          </button>
        <% else %>
          <button
            type="button"
            class="btn primary"
            id="accept"
            phx-click="open"
            phx-value-dialog="receive"
          >
            <.icon name={:box} />Принять товар
          </button>
        <% end %>
        <button
          type="button"
          class="text-link"
          id="to-stock"
          phx-click={JS.dispatch("app:reveal", to: "#stock-title")}
        >
          К закупке <.icon name={:down} />
        </button>
      </div>
    </section>
    """
  end

  defp receipt_strip(assigns) do
    product = assigns.product
    before = product.stock - assigns.receipt.qty
    old = Forecast.selected(product, before)

    assigns = assign(assigns, before: before, old_risk: old.risk)

    ~H"""
    <div class="ai-change receipt-banner" id="receipt-banner">
      <span class="ai-receipt">
        <.icon name={:box} />Приняли {Format.qty(@receipt.qty)} {if @receipt.source == "order",
          do: "из заказа",
          else: "сверх заказа"}
      </span>
      <span class="ai-delta">
        На складе <b>{Format.num(@before)} → {Format.qty(@product.stock)}</b>
      </span>
      <span class="ai-delta">
        <%= if @product.at_risk do %>
          До 7 января не хватит <b>{Format.qty(@product.selected.deficit)}</b>
        <% else %>
          К 7 января по расчёту останется <b>{Format.qty(@product.selected.leftover)}</b>
        <% end %>
      </span>
      <span :if={@old_risk != @product.selected.risk} class="ai-delta">
        Доход под риском <b>{Format.rub(@old_risk)} → {Format.rub(@product.selected.risk)}</b>
      </span>
    </div>
    """
  end

  def price_history(assigns) do
    rows = Sales.rows(assigns.product, assigns.period)
    focus = Enum.find(rows, &(&1.day == assigns.day))

    assigns =
      assign(assigns,
        rows: rows,
        focus: focus,
        regular: Sales.regular(rows),
        offers: Sales.discounted(rows)
      )

    ~H"""
    <section class="panel price-history">
      <div class="history-title">
        <div>
          <h2>Цена, продажи и заработок</h2>
          <span class="hint">
            {Format.day_range(Sales.first_day(@period), Sales.last_day())} · Ozon и Wildberries
          </span>
        </div>
        <.range_picker period={@period} />
      </div>
      <div class="history-grid">
        <.tracks
          product={@product}
          period={@period}
          rows={@rows}
          focus={@focus}
          offers={@offers}
        />
        <aside class="day-detail">
          <div class="day-nav">
            <button
              type="button"
              id="day-previous"
              phx-click="pick_day"
              phx-value-day={@day - 1}
              aria-label="Предыдущий день"
              disabled={@day == Sales.first_day(@period)}
            >
              <.icon name={:next} />
            </button>
            <time datetime={iso_day(@day)}>{Format.day_month(@day)}</time>
            <button
              type="button"
              id="day-next"
              phx-click="pick_day"
              phx-value-day={@day + 1}
              aria-label="Следующий день"
              disabled={@day == Sales.last_day()}
            >
              <.icon name={:next} />
            </button>
          </div>
          <.day_receipt focus={@focus} regular={@regular} />
        </aside>
      </div>
      <div class="history-footer">
        <span :if={@regular}>
          «Обычно» — среднее за {@regular.count} {Format.plural(@regular.count, "день", "дня", "дней")} без скидок в выбранном периоде.
        </span>
        Из продаж вычтены закупка, комиссии и доставка. Налоги и постоянные расходы не учтены.
      </div>
    </section>
    """
  end

  defp tracks(assigns) do
    %{rows: rows, period: period} = assigns
    prices = Enum.map(rows, & &1.price)
    {min_price, max_price} = Enum.min_max(prices)

    level = fn price ->
      if min_price == max_price,
        do: 50,
        else: 14 + 72 * (max_price - price) / (max_price - min_price)
    end

    step = 100 / period
    position = fn index -> (index + 0.5) * step end

    path =
      rows
      |> Enum.with_index()
      |> Enum.map_join(" ", fn {row, index} ->
        start = if index == 0, do: "M0 ", else: "V"
        "#{start}#{decimal(level.(row.price))} H#{decimal(step * (index + 1))}"
      end)

    points =
      rows
      |> Enum.with_index()
      |> Enum.map(fn {row, index} ->
        %{day: row.day, top: decimal(level.(row.price)), left: decimal(position.(index))}
      end)

    ticks =
      Enum.map(tick_indexes(period), fn index ->
        %{
          left: decimal(position.(index)),
          label: Format.day_month_short(Enum.at(rows, index).day)
        }
      end)

    assigns =
      assign(assigns,
        path: path,
        points: points,
        ticks: ticks,
        flags: flags(rows, position),
        min_price: min_price,
        max_price: max_price,
        position: decimal(position.(assigns.focus.day - Sales.first_day(period)))
      )

    ~H"""
    <div class="history-plot">
      <div class="history-legend">
        <span>
          <%= if @offers == [] do %>
            Все дни без скидок
          <% else %>
            <i></i>Дни со скидкой
          <% end %>
        </span>
        <span>Выберите день на графике</span>
      </div>
      <div
        class="sync-area"
        id="sync-area"
        phx-hook="Ticks"
        style={"--days:#{@period};--pos:#{@position}%"}
      >
        <div class="promo-bands">
          <span
            :for={row <- @rows}
            class={[row.discount > 0 && "is-promo", row.day == @focus.day && "is-day"]}
          ></span>
        </div>
        <div class="h-track unit-track">
          <div class="axis-name">Цена, ₽</div>
          <%= if @min_price == @max_price do %>
            <span class="scale middle">{Format.num(@max_price)}</span>
          <% else %>
            <span class="scale on-price" style="top:14%">{Format.num(@max_price)}</span>
            <span class="scale on-price" style="top:86%">{Format.num(@min_price)}</span>
          <% end %>
          <span
            :for={flag <- @flags}
            class={["deal-flag", flag.end? && "end-flag"]}
            style={flag.style}
          >
            −{flag.percent}%
          </span>
          <svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
            <path d={"#{@path} V100 H0 Z"} fill="#ef5b240c" />
            <path
              class="price-line"
              d={@path}
              fill="none"
              stroke="#dc4a16"
              stroke-width="2.5"
              stroke-linejoin="round"
              vector-effect="non-scaling-stroke"
            />
          </svg>
          <span
            :for={point <- @points}
            class={["price-point", point.day == @focus.day && "is-day"]}
            style={"top:#{point.top}%;left:#{point.left}%"}
          ></span>
        </div>
        <.bar_track
          rows={@rows}
          focus={@focus.day}
          key={:units}
          unit={10}
          title="Продано, шт."
          class="sold-track"
        />
        <.bar_track
          rows={@rows}
          focus={@focus.day}
          key={:keep}
          unit={1000}
          title="Осталось, ₽"
          class="balance-track"
        />
        <div class="date-axis">
          <span :for={tick <- @ticks} style={"left:#{tick.left}%"}>{tick.label}</span>
        </div>
        <span class="day-hair"></span>
        <span class="chosen-label">{Format.day_month_short(@focus.day)}</span>
        <form id="track-form" phx-change="track_day" phx-submit="track_day">
          <input
            id={"track-input-#{@period}"}
            class="track-input"
            type="range"
            name="day"
            min={Sales.first_day(@period)}
            max={Sales.last_day()}
            step="1"
            value={@focus.day}
            phx-hook="DayPicker"
            aria-label="Выберите день на графике цены, продаж и заработка"
            aria-valuetext={"#{Format.day_month(@focus.day)}. Цена #{Format.rub(@focus.price)}, продано #{Format.qty(@focus.units)} Осталось #{Format.rub(@focus.keep)}"}
          />
        </form>
      </div>
      <div class="quick-dates">
        <%= if @offers == [] do %>
          <span>
            Все {@period} дней цена за штуку оставалась {Format.rub(hd(@rows).price)}.
          </span>
        <% else %>
          <span>Дни со скидкой</span>
          <div>
            <button
              :for={row <- @offers}
              type="button"
              id={"pick-#{iso_day(row.day)}"}
              phx-click="pick_day"
              phx-value-day={row.day}
              aria-label={"#{Format.day_month(row.day)}, скидка #{Format.num(row.percent)}%"}
              aria-pressed={to_string(row.day == @focus.day)}
            >
              {Format.day_month_short(row.day)}
            </button>
          </div>
        <% end %>
      </div>
    </div>
    """
  end

  defp bar_track(assigns) do
    max = assigns.rows |> Enum.map(&Map.fetch!(&1, assigns.key)) |> Enum.max()
    assigns = assign(assigns, :limit, max(ceil(max / assigns.unit), 1) * assigns.unit)

    ~H"""
    <div class={["h-track", @class]}>
      <div class="axis-name">{@title}</div>
      <span class="scale high">{Format.num(@limit)}</span>
      <span class="scale low">0</span>
      <div class="day-bars">
        <span :for={row <- @rows} class={["h-slot", row.day == @focus && "is-day"]}>
          <span style={"height:#{percent(Map.fetch!(row, @key), @limit)}%"}></span>
        </span>
      </div>
    </div>
    """
  end

  defp day_receipt(assigns) do
    %{focus: focus, regular: regular} = assigns
    delta = if regular, do: Float.round(focus.keep - regular.keep, 2), else: 0.0

    assigns =
      assign(assigns,
        delta: delta,
        note: day_note(focus, regular, delta),
        rows: day_rows(focus, regular)
      )

    ~H"""
    <div id="read-day" class="read-day" aria-live="polite">
      <div class="date-status">
        <%= if @focus.discount > 0 do %>
          <.discount_label offer={@focus} />
        <% else %>
          <span class="no-deal">Без скидки</span>
        <% end %>
      </div>
      <div class="daily-balance">
        <div>Осталось за день</div>
        <strong>{Format.rub(@focus.keep)}</strong>
        <span :if={@regular} class={delta_class(@delta)}>{delta_text(@delta)}</span>
      </div>
      <table class="day-ledger" aria-label="Сравнение с обычным днём">
        <thead>
          <tr>
            <th></th>
            <th scope="col">Обычно</th>
            <th scope="col">{Format.day_month_short(@focus.day)}.</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={{name, usual, current, class} <- @rows} class={class}>
            <th scope="row">{name}</th>
            <td>{usual}</td>
            <td>{current}</td>
          </tr>
        </tbody>
      </table>
      <div class="reason"><.icon name={:calc} /><span>{@note}</span></div>
    </div>
    """
  end

  def totals_heading(assigns) do
    ~H"""
    <div class="report-heading">
      <h2>Итоги продаж</h2>
      <span class="hint">
        {Format.day_range(Sales.first_day(@period), Sales.last_day())}
      </span>
    </div>
    """
  end

  def stock_heading(assigns) do
    ~H"""
    <div class="report-heading" id="stock-title" tabindex="-1">
      <h2>Склад и закупки</h2>
      <span class="hint">
        На 23 декабря ·
        <%= if @product.transit > 0 do %>
          {Format.qty(@product.transit)} в пути к 7 января
        <% else %>
          Январская партия принята
        <% end %>
      </span>
    </div>
    """
  end

  def purchase(assigns) do
    ~H"""
    <section class={["panel purchase", if(@product.at_risk, do: "urgent", else: "fine")]}>
      <div class="above">
        <%= if @product.at_risk do %>
          <.icon name={:warn} />Есть риск дефицита
        <% else %>
          <.icon name={:check} />Запаса достаточно
        <% end %>
      </div>
      <h2>{purchase_title(@product.selected)}</h2>
      <div class="supply-calc">
        <div><span>Есть на складе</span><b>{Format.qty(@product.stock)}</b></div>
        <div><span>Спрос до 7 января</span><b>≈ {Format.qty(@product.selected.demand)}</b></div>
        <div>
          <span>{if @product.at_risk, do: "Нужно получить", else: "Нужно докупить"}</span>
          <b class={if(@product.at_risk, do: "risk-color", else: "gain")}>
            {Format.qty(@product.selected.deficit)}
          </b>
        </div>
      </div>
      <div class="supply-risk">
        <%= if @product.at_risk do %>
          <.line
            label="Можно недополучить"
            value={Format.rub(@product.selected.risk)}
            class="risk-color"
          />
          <p>
            {Format.qty(@product.selected.deficit)} × {Format.rub(@product.margin)} с одной продажи
          </p>
        <% else %>
          <.line
            label="Останется к поставке"
            value={Format.qty(@product.selected.leftover)}
            class="gain"
          />
          <p>В расчёте учтён только товар на складе.</p>
        <% end %>
      </div>
      <div class="card-foot">
        <button
          :if={@product.at_risk}
          type="button"
          class="btn primary"
          id="calc"
          phx-click="open"
          phx-value-dialog="calc"
        >
          <.icon name={:calc} />Рассчитать закупку
        </button>
        <button
          type="button"
          class={["btn", !@product.at_risk && "primary"]}
          id="receive"
          phx-click="open"
          phx-value-dialog="receive"
        >
          <.icon name={:box} />Принять товар
        </button>
      </div>
    </section>
    """
  end

  def pricing(assigns) do
    rows = Sales.rows(assigns.product, assigns.period)
    offers = Sales.discounted(rows)

    assigns =
      assign(assigns,
        today: Sales.offer(assigns.product, Sales.today()),
        sum: Sales.total(rows),
        offer_keep: offers != [] && Sales.total(offers).keep / length(offers),
        regular: Sales.regular(rows)
      )

    ~H"""
    <section class="panel pricing regular-price">
      <div class="price-top">
        <h2>Цена сегодня, {Format.day_month(Sales.today())}</h2>
        <span class="current-status">Без скидки</span>
      </div>
      <div class="price-value">
        <strong>{Format.rub(@today.price)}</strong> <span>за штуку</span>
      </div>
      <div class="one-item">
        <.line label="Закупка" value={"−" <> Format.rub(@product.purchase_cost)} />
        <.line label="Комиссии и доставка" value={"−" <> Format.rub(@product.fees)} />
        <.line
          label="Остаётся с одной штуки"
          value={Format.rub(@today.earned)}
          class="result"
        />
      </div>
      <p class="price-note">
        <%= if @offer_keep && @regular do %>
          В дни со скидкой в среднем оставалось <b>{Format.rub(@offer_keep)}</b>
          в день, без скидки — <b>{Format.rub(@regular.keep)}</b>.
        <% else %>
          За {@period} дней продали {Format.qty(@sum.units)} После затрат на товар и продажу осталось в среднем
          <b>{Format.rub(@sum.keep / @period)}</b> в день.
        <% end %>
      </p>
    </section>
    """
  end

  def evidence(assigns) do
    selected = assigns.product.selected

    assigns =
      assign(assigns,
        selected: selected,
        history: demand_history(assigns.product),
        morning: Forecast.shortage_morning(selected, assigns.product.stock)
      )

    ~H"""
    <details
      class="panel folded"
      id={"basis-#{@product.id}"}
      phx-mounted={JS.ignore_attributes("open")}
    >
      <summary id={"basis-summary-#{@product.id}"}>
        <.icon name={:calendar} />Как получили прогноз в {Format.qty(@selected.demand)}
        <.icon name={:down} />
      </summary>
      <div class="explained">
        <div>
          <h3>Как часто покупают</h3>
          <p>{@history}</p>
          <p>{@product.past_season}</p>
        </div>
        <div>
          <.line
            label="23–31 декабря"
            value={"9 дней × #{@selected.dec_rate} = #{Format.qty(9 * @selected.dec_rate)}"}
          />
          <.line
            label="1–6 января"
            value={"6 дней × #{@selected.jan_rate} = #{Format.qty(6 * @selected.jan_rate)}"}
          />
          <.line
            label="Купят за 15 дней"
            value={Format.qty(@selected.demand)}
            class="result"
          />
          <p :if={@morning} class="hint">
            В начале дня {shortage_date(@selected)} на складе будет {Format.qty(@morning.stock)} при спросе {Format.qty(
              @morning.demand
            )}
          </p>
        </div>
      </div>
    </details>
    """
  end

  def stock_history(assigns) do
    ~H"""
    <details
      class="panel folded"
      id={"orders-#{@product.id}"}
      phx-mounted={JS.ignore_attributes("open")}
    >
      <summary id={"orders-summary-#{@product.id}"}>
        <.icon name={:box} />Заказы и остаток<.icon name={:down} />
      </summary>
      <div class="explained">
        <div>
          <.line label="На начало 25 ноября" value={Format.qty(@product.opening)} />
          <.line
            label="Поступило 28 ноября"
            value={"+" <> Format.qty(@product.received)}
          />
          <.line
            label="Продано за 25 ноября – 22 декабря"
            value={"−" <> Format.qty(@product.opening + @product.received - @product.base_stock)}
          />
          <.line label="Принято сегодня" value={"+" <> Format.qty(@product.accepted)} />
          <.line
            label="Сейчас на складе"
            value={Format.qty(@product.stock)}
            class="result"
          />
        </div>
        <div>
          <h3>Поставка 7 января</h3>
          <p>
            15 декабря заказали {Format.qty(@product.order_size)}
            <%= if @product.transit > 0 do %>
              Принято из заказа {Format.qty(@product.from_order)} Ожидаем ещё {Format.qty(
                @product.transit
              )} Поставка 7 января поступит после расчётного периода.
            <% else %>
              Всю партию уже приняли.
            <% end %>
          </p>
        </div>
      </div>
    </details>
    """
  end

  def platforms(assigns) do
    last = Sales.previous_last_day(assigns.period)
    now = Sales.period_total([assigns.product], assigns.period)
    before = Sales.period_total([assigns.product], assigns.period, last)

    assigns =
      assign(assigns,
        previous_label: short_range(last - assigns.period + 1, last),
        current_label: short_range(Sales.first_day(assigns.period), Sales.last_day()),
        rows: [
          {"Ozon", before.ozon, now.ozon},
          {"Wildberries", before.wildberries, now.wildberries},
          {"Всего", before.units, now.units}
        ]
      )

    ~H"""
    <details
      class="panel folded"
      id={"platforms-#{@product.id}"}
      phx-mounted={JS.ignore_attributes("open")}
    >
      <summary id={"platforms-summary-#{@product.id}"}>
        <.icon name={:bars} />Продажи по площадкам<.icon name={:down} />
      </summary>
      <div class="extra-pad">
        <table class="data-table">
          <thead>
            <tr>
              <th scope="col">Площадка</th>
              <th scope="col">{@previous_label}</th>
              <th scope="col">{@current_label}</th>
              <th scope="col">Изменение</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{name, before, now} <- @rows}>
              <td data-label="Площадка">{name}</td>
              <td data-label={@previous_label}>{Format.qty(before)}</td>
              <td data-label={@current_label}>{Format.qty(now)}</td>
              <td data-label="Изменение">{Format.pct(before, now)}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </details>
    """
  end

  def onboarding_hint(assigns) do
    ~H"""
    <div class="onboarding-layer" id="onboarding-layer" phx-hook="OnboardingPointer">
      <div
        class="onboarding-backdrop"
        phx-click="dismiss_onboarding"
        aria-hidden="true"
      >
      </div>
      <div
        class="panel onboarding-card"
        id="onboarding-hint"
        role="dialog"
        aria-modal="true"
        aria-labelledby="onboarding-title"
      >
        <span class="onboarding-arrow" aria-hidden="true"></span>
        <div class="onboarding-head">
          <span class="onboarding-kicker"><.icon name={:book} />Гид для проверяющего</span>
          <button
            type="button"
            class="x"
            id="onboarding-close"
            phx-click="dismiss_onboarding"
            aria-label="Закрыть подсказку"
          >
            <.icon name={:close} />
          </button>
        </div>
        <h2 id="onboarding-title">Описание того, что сделано — по кнопке «О решении» сверху</h2>
        <p>
          Откройте подробную презентацию продукта: зачем нужен EXPIM Control, как читать графики,
          акции и прогноз дефицита, как устроен ИИ-аналитик и что покликать для проверки.
        </p>
        <ul class="onboarding-points">
          <li>Что реализовано в тестовом задании и какую задачу решает</li>
          <li>Как интерпретировать деньги, скидки и риск до поставки</li>
          <li>Пошаговый маршрут проверки продукта за 5 минут</li>
        </ul>
        <div class="onboarding-actions">
          <a
            href="/guide"
            target="_blank"
            rel="noopener"
            class="btn primary"
            id="onboarding-open"
          >
            <.icon name={:book} />Открыть описание
          </a>
          <button
            type="button"
            class="btn"
            id="onboarding-dismiss"
            phx-click="dismiss_onboarding"
          >
            Перейти к приложению
          </button>
        </div>
      </div>
    </div>
    """
  end

  def modal(assigns) do
    ~H"""
    <dialog
      id={@id}
      phx-hook="Modal"
      phx-mounted={JS.ignore_attributes("open")}
      aria-labelledby={@id <> "-title"}
    >
      <div class="dialog-head">
        <h2 id={@id <> "-title"}>{@title}</h2>
        <button
          type="button"
          class="x"
          id={@id <> "-close"}
          phx-click="close_dialog"
          aria-label="Закрыть"
        >
          <.icon name={:close} />
        </button>
      </div>
      <div class="modal-body">{render_slot(@inner_block)}</div>
      <div class="dialog-actions">{render_slot(@actions)}</div>
    </dialog>
    """
  end

  def help_dialog(assigns) do
    ~H"""
    <.modal id="help-dialog" title="Как считаем">
      <p>
        <b>Продали на</b> — сумма всех продаж по фактическим ценам со скидками. В демо нет возвратов.
      </p>
      <p>
        <b>Цена сегодня</b>
        действует на 23 декабря. Для средней цены делим сумму продаж за выбранный период на число проданных штук. Дни со скидкой учитываем по цене, которую заплатили покупатели.
      </p>
      <p>
        <b>Затраты на продажи</b>
        — закупочная цена проданных штук, комиссии и доставка. В день приёмки поставки в эти расходы не попадают.
      </p>
      <p>
        <b>Осталось с продаж</b>
        — то, что останется после этих затрат. Из этой суммы ещё нужно вычесть налоги и постоянные расходы, например аренду.
      </p>
      <p>
        <b>Склад.</b>
        Сравниваем остаток на утро 23 декабря с прогнозом до поставки 7 января. Прогноз строится по 28 дням с 25.11 по 22.12 с поправкой на праздники. Период графика меняет только отчёт о продажах.
      </p>
      <p>
        <b>Данные для примера.</b>
        Цены, закупка, комиссии и доставка условные. К продажам «Чёрной ванили» добавлены демонстрационные акции 1, 10–11, 18 и 22 декабря. Одна лишь динамика графика не доказывает, что изменение спроса вызвала скидка. Для сравнения двух периодов по 30 дней продажи за 24–27 октября приняты равными продажам 28 октября.
      </p>
      <:actions>
        <button type="button" class="btn primary" id="help-ok" phx-click="close_dialog">
          Понятно
        </button>
      </:actions>
    </.modal>
    """
  end

  def breakdown_dialog(assigns) do
    last = Sales.previous_last_day(assigns.period)

    assigns =
      assign(assigns,
        now: Sales.period_total(assigns.products, assigns.period),
        before: Sales.period_total(assigns.products, assigns.period, last),
        previous_label: short_range(last - assigns.period + 1, last),
        current_label: short_range(Sales.first_day(assigns.period), Sales.last_day())
      )

    ~H"""
    <.modal id="breakdown-dialog" title="Сколько потратили на продажи">
      <p class="hint">{@scope} · Ozon и Wildberries</p>
      <div class="breakdown">
        <div class="cost-row dates">
          <span>За {@period} дней</span><span>{@previous_label}</span><span>{@current_label}</span>
        </div>
        <div
          :for={
            {label, key, class} <- [
              {"Продали", :units, nil},
              {"Сумма продаж", :sales, nil},
              {"Затраты всего", :cost, nil},
              {"Закупка проданных товаров", :buy, "sub"},
              {"Комиссии и доставка", :fee, "sub"},
              {"Осталось", :keep, "result"}
            ]
          }
          class={["cost-row", class]}
          data-row={key}
        >
          <span>{label}</span>
          <b>{amount(@before, key)}</b>
          <b>{amount(@now, key)}</b>
        </div>
      </div>
      <p>
        Учитываем закупочную стоимость только проданных штук. Товар, который ещё на складе, попадёт в расходы после продажи.
      </p>
      <p class="hint">
        Остаток посчитан до налогов и постоянных расходов. Для остатка на счёте нужны фактические платежи.
      </p>
      <:actions>
        <button type="button" class="btn primary" id="breakdown-ok" phx-click="close_dialog">
          Понятно
        </button>
      </:actions>
    </.modal>
    """
  end

  def calc_dialog(assigns) do
    %{product: product, early: early} = assigns
    deficit = product.selected.deficit
    most = min(deficit, product.transit)

    assigns =
      assign(assigns,
        deficit: deficit,
        choices: [{0, "Ни одной"}, {div(most, 2), nil}, {most, nil}],
        plan: Forecast.purchase_plan(deficit, product.transit, product.purchase_cost, early)
      )

    ~H"""
    <.modal id="calc-dialog" title="Сколько нужно докупить">
      <%= if @deficit == 0 do %>
        <p>
          <b>{@product.name}.</b> Запаса на складе теперь хватает до 7 января, докупать не нужно.
        </p>
      <% else %>
        <p>
          <b>{@product.name}.</b>
          Не хватает {Format.qty(@deficit)} до 7 января. Уже заказано {Format.qty(@product.transit)} Сначала проверьте, сколько из них поставщик привезёт к утру {shortage_date(
            @product.selected
          )}.
        </p>
        <form id="calc-form" class="choices" phx-change="calc_changed" phx-submit="calc_changed">
          <label for="early">Сколько штук привезут вовремя?</label>
          <div>
            <input
              id="early"
              name="early"
              type="text"
              inputmode="numeric"
              autocomplete="off"
              class="input"
              value={@early}
              aria-invalid={to_string(@plan == :error)}
              aria-describedby="budget"
              autofocus
            />
            <button
              :for={{{value, label}, index} <- Enum.with_index(@choices)}
              type="button"
              class="btn"
              id={"early-choice-#{index}"}
              phx-click="calc_set"
              phx-value-early={value}
            >
              {label || Format.qty(value)}
            </button>
          </div>
        </form>
        <div id="budget" aria-live="polite">
          <%= case @plan do %>
            <% :error -> %>
              <div class="error">Введите целое число от 0 до {@product.transit}.</div>
            <% {:ok, plan} -> %>
              <div class="math-box">
                <.line label="Не хватает" value={Format.qty(@deficit)} />
                <.line
                  label="Привезут из заказа"
                  value={if(plan.early > 0, do: "−", else: "") <> Format.qty(plan.early)}
                />
                <.line
                  label="Докупить отдельно"
                  value={Format.qty(plan.missing)}
                  class="result"
                />
                <div class="budget-total">
                  <span>
                    <%= if plan.missing > 0 do %>
                      {Format.num(plan.missing)} × {Format.rub(@product.purchase_cost)} за штуку
                    <% else %>
                      Дополнительная закупка
                    <% end %>
                  </span>
                  <strong>{Format.rub(plan.cost)}</strong>
                </div>
              </div>
              <p>
                <%= cond do %>
                  <% plan.missing > 0 -> %>
                    Найдите ещё {Format.qty(plan.missing)} с доставкой к утру {shortage_date(
                      @product.selected
                    )}. Перед покупкой согласуйте уменьшение январской партии, чтобы не получить лишний товар.
                  <% plan.left == 0 -> %>
                    Докупать не нужно: хватит уже заказанных товаров. Согласуйте перенос с поставщиком. Весь заказ приедет раньше.
                  <% true -> %>
                    Докупать не нужно: хватит уже заказанных товаров. Согласуйте перенос с поставщиком. На 7 января останется получить {Format.qty(
                      plan.left
                    )}
                <% end %>
              </p>
          <% end %>
        </div>
        <p class="hint">
          Для примера берём обычную цену закупки. Срок и цену срочной доставки нужно уточнить. Это расчёт без оформления заказа.
        </p>
      <% end %>
      <:actions>
        <button type="button" class="btn primary" id="calc-ok" phx-click="close_dialog">
          Вернуться к товару
        </button>
      </:actions>
    </.modal>
    """
  end

  def receive_dialog(assigns) do
    %{product: product, kind: kind} = assigns

    assigns =
      assign(assigns,
        offer_order?: product.transit > 0 or kind == "order",
        preview: receipt_preview(product, assigns.qty, kind)
      )

    ~H"""
    <.modal id="receive-dialog" title="Принять товар">
      <div class="product-tag"><.bottle product={@product} />{@product.name}</div>
      <form id="receipt" phx-change="receipt_changed" phx-submit="receipt_submit" novalidate>
        <fieldset>
          <legend>Откуда товар?</legend>
          <label>
            <input
              id="kind-extra"
              type="radio"
              name="kind"
              value="extra"
              checked={@kind == "extra"}
            /> Дополнительная партия сверх заказа
          </label>
          <label :if={@offer_order?}>
            <input
              id="kind-order"
              type="radio"
              name="kind"
              value="order"
              checked={@kind == "order"}
            /> Из заказа на 7 января · в пути {Format.qty(@product.transit)}
          </label>
          <p :if={@product.transit == 0} class="hint">Весь заказ на 7 января уже принят.</p>
        </fieldset>
        <label class="qty-input" for="qty">Сколько штук приняли?</label>
        <input
          type="text"
          inputmode="numeric"
          id="qty"
          name="qty"
          class="input"
          autocomplete="off"
          placeholder="Например, 600"
          value={@qty}
          aria-invalid={@error && "true"}
          aria-describedby="receipt-error"
          autofocus
        />
        <input type="hidden" name="operation_key" value={@operation_key} />
        <div class="qty-samples">
          <button
            :for={sample <- [100, 600]}
            type="button"
            class="btn"
            id={"sample-#{sample}"}
            phx-click="receipt_sample"
            phx-value-qty={sample}
            disabled={@kind == "order" and sample > @product.transit}
          >
            {Format.qty(sample)}
          </button>
        </div>
        <div id="receipt-error" role="alert">
          <p :if={@error} class="error">{@error}</p>
        </div>
        <div id="preview" aria-live="polite">
          <%= case @preview do %>
            <% {:ok, preview} -> %>
              <div class="math-box">
                <.line
                  label="На складе после приёмки"
                  value={Format.qty(preview.stock)}
                />
                <.line label="Останется в пути" value={Format.qty(preview.transit)} />
                <.line
                  label="До поставки"
                  value={
                    if preview.deficit > 0,
                      do: "Не хватит " <> Format.qty(preview.deficit),
                      else: "Хватит"
                  }
                  class="result"
                />
              </div>
            <% :over_order -> %>
              <p :if={!@error} class="error">
                Из этого заказа можно принять ещё не больше {Format.qty(@product.transit)}
              </p>
            <% :none -> %>
          <% end %>
        </div>
      </form>
      <p class="hint">
        После приёмки ИИ-аналитик проверит новый остаток и обновит выводы. Итоги прошлых продаж останутся прежними.
      </p>
      <:actions>
        <button type="button" class="btn" id="receive-cancel" phx-click="close_dialog">Отмена</button>
        <button
          type="submit"
          form="receipt"
          class="btn primary"
          id="save"
          phx-disable-with="Сохраняем…"
        >
          Принять на склад
        </button>
      </:actions>
    </.modal>
    """
  end

  def reset_dialog(assigns) do
    ~H"""
    <.modal id="reset-dialog" title="Восстановить демоданные?">
      <p>Вернутся исходные остатки и заказы. Записи в журнале приёмок очистятся.</p>
      <div :if={@error} role="alert" class="notice error">
        <.icon name={:warn} />Демоданные не изменились. Попробуйте ещё раз.
      </div>
      <:actions>
        <button type="button" class="btn" id="cancel-reset" phx-click="close_dialog" autofocus>
          Отмена
        </button>
        <button type="button" class="btn primary" id="confirm-reset" phx-click="confirm_reset">
          Восстановить
        </button>
      </:actions>
    </.modal>
    """
  end

  def last_analysis_panel(assigns) do
    assigns =
      assign(assigns,
        stocks: if(assigns.analysis, do: Expim.Analysis.stocks(assigns.analysis), else: %{}),
        actual?:
          assigns.analysis != nil and assigns.analysis.state_key == assigns.snapshot.state_key
      )

    ~H"""
    <section class="panel block" id="last">
      <h2>
        Последний полный анализ <span :if={@analysis && @actual?} class="badge status">Актуален</span>
        <span :if={@analysis && !@actual?} class="badge warning">Устарел</span>
      </h2>
      <%= if @analysis do %>
        <p class="snapshot">
          Подготовлен · {Clock.format_datetime(@analysis.completed_at)} по Москве
        </p>
        <p class="muted">Остатки на 23.12.2026</p>
        <.line
          :for={product <- @snapshot.products}
          label={product.name}
          value={Format.qty(Map.get(@stocks, product.id, 0))}
        />
      <% else %>
        <div class="notice">Готового анализа пока нет</div>
      <% end %>
    </section>
    """
  end

  def accepted_time(result) do
    {:ok, accepted_at, _offset} = DateTime.from_iso8601(result["accepted_at"])
    Clock.format_datetime(accepted_at)
  end

  defp calc_line(%{selected: %{deficit: deficit} = selected, transit: transit})
       when deficit > 0 do
    "Запросить раньше: #{Format.qty(deficit)} из #{Format.qty(transit)} в пути, к утру #{shortage_date(selected)}. Срок с поставщиком не подтверждён"
  end

  defp calc_line(%{transit: transit}) when transit > 0,
    do: "В пути #{Format.qty(transit)}, поставка 7 января"

  defp calc_line(_product), do: "Заказ получен полностью"

  def iso_day(offset), do: Date.to_iso8601(Date.add(@demo_date, offset))

  defp source_label("order"), do: "Из январского заказа"
  defp source_label(_source), do: "Дополнительная партия"

  defp status_class(phase) when phase in [:waiting, :checking], do: "working"
  defp status_class(:ready), do: "done"
  defp status_class(_phase), do: "error"

  defp versus(now, before) when now == before, do: "сейчас столько же"

  defp versus(now, before) do
    word = if now > before, do: "больше", else: "меньше"
    "сейчас на #{Format.rub(abs(now - before))} #{word}"
  end

  defp kept_versus_yesterday(0), do: "С продаж осталось столько же, сколько накануне."

  defp kept_versus_yesterday(change) do
    word = if change > 0, do: "больше", else: "меньше"
    "С продаж осталось на #{Format.rub(abs(change))} #{word}, чем накануне."
  end

  defp versus_regular_day(diff) when diff == 0, do: "столько же, сколько в день без скидки"

  defp versus_regular_day(diff) do
    word = if diff > 0, do: "больше", else: "меньше"
    "на #{Format.rub(abs(diff))} #{word}, чем в день без скидки"
  end

  defp delta_class(delta) when delta > 0, do: "gain"
  defp delta_class(delta) when delta < 0, do: "risk-color"
  defp delta_class(_delta), do: "neutral"

  defp delta_text(delta) when delta == 0, do: "Столько же, сколько обычно"

  defp delta_text(delta) do
    word = if delta > 0, do: "больше", else: "меньше"
    "На #{Format.rub(abs(delta))} #{word}, чем обычно"
  end

  defp day_rows(focus, regular) do
    usual = fn key, format -> if regular, do: format.(Map.fetch!(regular, key)), else: "—" end

    [
      {"Цена за штуку", usual.(:price, &Format.rub/1), Format.rub(focus.price), "unit-price"},
      {"Продано", usual.(:units, &Format.qty/1), Format.qty(focus.units), nil},
      {"Сумма продаж", usual.(:sales, &Format.rub/1), Format.rub(focus.sales), nil},
      {"С одной штуки", usual.(:earned, &Format.rub/1), Format.rub(focus.earned), nil},
      {"Осталось за день", usual.(:keep, &Format.rub/1), Format.rub(focus.keep), "per-day"}
    ]
  end

  defp day_note(_focus, nil, _delta) do
    "В этом периоде не было дней без скидки. Выберите более длинный период для сравнения."
  end

  defp day_note(%{discount: discount, earned: earned} = focus, regular, delta)
       when discount > 0 and earned > 0 do
    needed = ceil(regular.keep / earned)

    outcome =
      cond do
        delta > 0 ->
          "Продали #{Format.qty(focus.units)} Разница в #{Format.qty(focus.units - needed)} принесла ещё #{Format.rub(delta)}."

        delta < 0 ->
          "Продали #{Format.qty(focus.units)} До обычного заработка не хватило #{Format.qty(needed - focus.units)}"

        true ->
          "Продали ровно #{Format.qty(focus.units)} Рост продаж полностью покрыл скидку."
      end

    "С каждой штуки осталось #{Format.rub(earned)}. Для обычных #{Format.rub(regular.keep)} нужно продать #{Format.qty(needed)} #{outcome}"
  end

  defp day_note(focus, _regular, delta) when delta == 0 do
    "День без скидки. При цене #{Format.rub(focus.price)} с каждой продажи осталось #{Format.rub(focus.earned)}."
  end

  defp day_note(focus, regular, _delta) do
    "Цена не менялась. Продали #{Format.qty(focus.units)} при среднем объёме #{Format.qty(regular.units)} в день. С каждой штуки осталось #{Format.rub(focus.earned)}."
  end

  defp shortage_date(selected), do: Format.day_month(56 + selected.full_days)

  defp purchase_title(%{deficit: deficit} = selected) when deficit > 0,
    do: "Товар может закончиться #{shortage_date(selected)}"

  defp purchase_title(%{leftover: 0}), do: "Товара хватит до поставки впритык"
  defp purchase_title(selected), do: "К 7 января останется #{Format.qty(selected.leftover)}"

  defp demand_history(%{weeks: weeks} = product) when is_list(weeks) do
    {first, [last]} = Enum.split(weeks, -1)

    "По неделям за последние 28 дней продавали #{Enum.join(first, ", ")} и #{last} шт. в день. Обычный темп за четыре недели — #{product.typical} шт. в день."
  end

  defp demand_history(%{promos: [_ | _] = promos} = product) do
    days = length(promos)

    "Из последних 28 дней со скидкой прошли #{days}. В остальные #{28 - days} дня продавали по #{product.typical} шт. Прогноз исходит из продаж без новых акций."
  end

  defp demand_history(product),
    do: "Последние четыре недели продавали по #{product.typical} шт. в день."

  defp receipt_preview(product, qty, kind) do
    case Integer.parse(String.trim(qty)) do
      {value, ""} when value > 0 ->
        if kind == "order" and value > product.transit do
          :over_order
        else
          stock = product.stock + value
          transit = if kind == "order", do: product.transit - value, else: product.transit
          deficit = Forecast.selected(product, stock).deficit

          {:ok, %{stock: stock, transit: transit, deficit: deficit}}
        end

      _ ->
        :none
    end
  end

  defp flags(rows, position) do
    last = length(rows) - 1

    rows
    |> Enum.with_index()
    |> Enum.chunk_by(fn {row, _index} -> row.price end)
    |> Enum.filter(fn [{row, _index} | _] -> row.discount > 0 end)
    |> Enum.map(fn [{row, from} | _] = run ->
      {_row, to} = List.last(run)

      %{
        style: "--at:#{decimal(position.((from + to) / 2))}%",
        percent: Format.num(row.percent),
        end?: to == last
      }
    end)
  end

  defp tick_indexes(7), do: [0, 2, 4, 6]
  defp tick_indexes(period), do: Enum.map(0..5, &round((period - 1) * &1 / 5))

  defp axis_step(true, largest) when largest >= 150_000, do: 50_000
  defp axis_step(true, largest) when largest >= 85_000, do: 30_000
  defp axis_step(true, largest) when largest >= 60_000, do: 20_000
  defp axis_step(true, _largest), do: 5_000
  defp axis_step(false, largest) when largest >= 150, do: 40
  defp axis_step(false, largest) when largest > 70, do: 25
  defp axis_step(false, largest) when largest > 40, do: 12
  defp axis_step(false, _largest), do: 5

  defp axis_label(0, _money?), do: "0"
  defp axis_label(value, true), do: "#{Format.num(div(value, 1000))} тыс."
  defp axis_label(value, false), do: Format.num(value)

  defp chart_value_text(products, day, money?) do
    row = Sales.combined_day(products, day)
    value = if money?, do: Format.rub(row.sales), else: Format.qty(row.units)
    "#{Format.day_month(day)} · #{value}"
  end

  defp amount(total, :units), do: Format.qty(total.units)
  defp amount(total, key), do: Format.rub(Map.fetch!(total, key))

  defp short_range(from, to) do
    "#{Format.short_date(Format.date_from_offset(from))}–#{Format.short_date(Format.date_from_offset(to))}"
  end

  defp percent(value, total), do: decimal(100 * value / total)

  defp decimal(value), do: :erlang.float_to_binary(value / 1, decimals: 4)
end
