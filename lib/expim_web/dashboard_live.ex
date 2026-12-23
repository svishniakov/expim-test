defmodule ExpimWeb.DashboardLive do
  use Phoenix.LiveView

  import ExpimWeb.Components

  alias Expim.{Analyst, DemoData, Format, Inventory, Receipt, Sales}

  @quantity_error "Введите целое число штук больше нуля."
  @demo_date ~D[2026-10-28]

  @impl true
  def mount(_params, session, socket) do
    token = session["session_token"]

    if session["authenticated"] == true and is_binary(token) do
      if connected?(socket) do
        Phoenix.PubSub.subscribe(Expim.PubSub, Inventory.topic())
        ExpimWeb.Auth.subscribe_session(token)
      end

      onboarding_open =
        session["show_onboarding"] == true and not ExpimWeb.Auth.onboarding_dismissed?(token)

      socket =
        socket
        |> assign(:session_token, token)
        |> assign(base_assigns())
        |> assign(:onboarding_open, onboarding_open)
        |> load_state()

      {:ok, socket}
    else
      {:ok, redirect(socket, to: "/login")}
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    case {socket.assigns.live_action, params} do
      {:product, %{"id" => id} = params} ->
        case DemoData.product(id) do
          nil -> {:noreply, push_navigate(socket, to: "/summary")}
          product -> {:noreply, open_product(socket, product, params["date"])}
        end

      {:settings, _params} ->
        {:noreply, open_settings(socket)}

      {:summary, _params} ->
        {:noreply, open_summary(socket)}
    end
  end

  defp open_summary(socket) do
    focus =
      case socket.assigns do
        %{current_action: :product, product_id: nil} -> "page-title"
        %{current_action: :product, product_id: id} -> "row-" <> id
        %{current_action: :settings} -> "page-title"
        _ -> nil
      end

    socket
    |> assign(
      product_id: nil,
      current_action: :summary,
      current_path: "/summary",
      dialog: nil
    )
    |> focus_page(focus)
    |> load_state()
  end

  defp open_settings(socket) do
    %{current_action: previous, current_path: path} = socket.assigns

    return_to =
      if previous in [nil, :settings], do: socket.assigns.return_to, else: path

    socket
    |> assign(
      return_to: return_to,
      current_action: :settings,
      current_path: "/settings",
      dialog: nil
    )
    |> focus_page(previous && "page-title")
    |> load_state()
  end

  defp open_product(socket, product, date) do
    %{current_action: previous, product_id: previous_id, period: period} = socket.assigns
    returning? = previous == :settings and previous_id == product.id

    day =
      cond do
        day = day_from_date(date, period) -> day
        returning? -> socket.assigns.day
        true -> default_day(product, period)
      end

    socket
    |> assign(
      product_id: product.id,
      day: day,
      current_action: :product,
      current_path: "/products/" <> product.id,
      dialog: nil
    )
    |> focus_page(previous && "page-title")
    |> load_state()
  end

  defp focus_page(socket, nil), do: socket
  defp focus_page(socket, id), do: push_event(socket, "focus", %{id: id, top: true})

  @impl true
  def handle_event("set_period", %{"period" => value}, socket) do
    case parse_integer(value) do
      period when period in [7, 14, 30] ->
        {:noreply, set_period(socket, period)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("chart_mode", %{"mode" => mode}, socket) when mode in ["money", "units"] do
    {:noreply, assign(socket, :chart_mode, mode)}
  end

  def handle_event("chart_day", %{"day" => value}, socket) do
    {:noreply, assign_day(socket, :cursor, value)}
  end

  def handle_event(event, %{"day" => value}, socket) when event in ["track_day", "pick_day"] do
    {:noreply, assign_day(socket, :day, value)}
  end

  def handle_event("open", %{"dialog" => dialog}, socket) do
    {:noreply, open_dialog(socket, dialog)}
  end

  def handle_event("close_dialog", _params, socket) do
    {:noreply, assign(socket, dialog: nil, reset_error: false)}
  end

  def handle_event("calc_changed", %{"early" => early}, socket) do
    {:noreply, assign(socket, :early, early)}
  end

  def handle_event("calc_set", %{"early" => early}, socket) do
    {:noreply, assign(socket, :early, early)}
  end

  def handle_event("receipt_changed", params, socket) do
    {:noreply, socket |> assign_receipt(params) |> assign(:qty_error, nil)}
  end

  def handle_event("receipt_sample", %{"qty" => qty}, socket) do
    {:noreply, assign(socket, qty: qty, qty_error: nil)}
  end

  def handle_event("receipt_submit", params, %{assigns: %{product_id: id}} = socket)
      when is_binary(id) do
    {:noreply, socket |> assign_receipt(params) |> submit_receipt()}
  end

  def handle_event("retry", %{"id" => analysis_id}, socket) do
    case Inventory.retry_analysis(analysis_id) do
      {:ok, _analysis} ->
        {:noreply,
         socket |> load_state() |> push_event("focus", %{id: "analyst-card", top: false})}

      {:error, _reason} ->
        {:noreply, load_state(socket)}
    end
  end

  def handle_event("confirm_reset", _params, socket) do
    case Inventory.restore_demo() do
      {:ok, _result} ->
        socket =
          socket
          |> assign(
            dialog: nil,
            reset_error: false,
            cursor: Sales.last_day(),
            product_id: nil
          )
          |> load_state()
          |> push_patch(to: "/summary")

        {:noreply, socket}

      {:error, :storage} ->
        {:noreply, assign(socket, :reset_error, true)}
    end
  end

  def handle_event("dismiss_onboarding", _params, socket) do
    ExpimWeb.Auth.dismiss_onboarding(socket.assigns.session_token)
    {:noreply, assign(socket, :onboarding_open, false)}
  end

  def handle_event("logout", _params, socket) do
    ExpimWeb.Auth.revoke_session(socket.assigns.session_token)
    {:noreply, redirect(socket, to: "/logout")}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:inventory_changed}, socket) do
    {:noreply, load_state(socket)}
  end

  def handle_info({:analysis_checking, analysis_id}, socket) do
    socket = assign(socket, :checking_id, analysis_id)
    {:noreply, assign(socket, :analyst, analyst_state(socket.assigns.snapshot, analysis_id))}
  end

  def handle_info({:session_closed, token}, socket) do
    if token == socket.assigns.session_token do
      {:noreply, redirect(socket, to: "/logout")}
    else
      {:noreply, socket}
    end
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp set_period(socket, period) do
    first = Sales.first_day(period)
    %{cursor: cursor, day: day, product_id: product_id} = socket.assigns

    day =
      cond do
        is_nil(product_id) -> day
        day >= first -> day
        true -> default_day(DemoData.product(product_id), period)
      end

    assign(socket,
      period: period,
      cursor: if(cursor >= first, do: cursor, else: Sales.last_day()),
      day: day
    )
  end

  defp assign_day(socket, key, value) do
    day = parse_integer(value)

    if is_integer(day) and day >= Sales.first_day(socket.assigns.period) and
         day <= Sales.last_day() do
      assign(socket, key, day)
    else
      socket
    end
  end

  defp open_dialog(socket, "help"), do: assign(socket, :dialog, :help)

  defp open_dialog(socket, "reset"),
    do: assign(socket, dialog: :reset, reset_error: false)

  defp open_dialog(%{assigns: %{current_action: action}} = socket, "breakdown")
       when action in [:summary, :product],
       do: assign(socket, :dialog, :breakdown)

  defp open_dialog(%{assigns: %{current_action: :product}} = socket, "calc"),
    do: assign(socket, dialog: :calc, early: "0")

  defp open_dialog(%{assigns: %{current_action: :product}} = socket, "receive") do
    assign(socket,
      dialog: :receive,
      qty: "",
      kind: "extra",
      qty_error: nil,
      operation_key: Ecto.UUID.generate()
    )
  end

  defp open_dialog(socket, _dialog), do: socket

  defp assign_receipt(socket, params) do
    %{qty: qty, kind: kind, operation_key: key} = socket.assigns

    assign(socket,
      qty: text_param(params, "qty", qty),
      kind: if(params["kind"] in Receipt.sources(), do: params["kind"], else: kind),
      operation_key: text_param(params, "operation_key", key)
    )
  end

  defp text_param(params, name, default) do
    case params[name] do
      value when is_binary(value) -> value
      _ -> default
    end
  end

  defp submit_receipt(socket) do
    %{product_id: product_id, qty: qty, kind: kind, operation_key: key} = socket.assigns

    result =
      case parse_integer(String.trim(qty)) do
        quantity when is_integer(quantity) and quantity > 0 ->
          Inventory.create_receipt(product_id, quantity, key, kind)

        _ ->
          {:error, :invalid_quantity}
      end

    case result do
      {:ok, _receipt} ->
        socket
        |> assign(
          dialog: nil,
          qty: "",
          kind: "extra",
          qty_error: nil,
          operation_key: Ecto.UUID.generate()
        )
        |> load_state()
        |> push_event("focus", %{id: "analyst-card", top: true})

      {:error, {:over_order, remaining}} ->
        socket
        |> assign(
          dialog: :receive,
          qty_error: "Из этого заказа можно принять ещё не больше #{Format.qty(remaining)}"
        )
        |> load_state()

      {:error, :storage} ->
        assign(socket,
          dialog: :receive,
          qty_error: "Приёмка не сохранена. Попробуйте ещё раз."
        )

      {:error, _reason} ->
        assign(socket, dialog: :receive, qty_error: @quantity_error)
    end
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(
        assigns,
        :show_onboarding,
        assigns.onboarding_open and assigns.live_action == :summary
      )

    ~H"""
    <.app_header analyst={@analyst} onboarding_open={@show_onboarding} />

    <%= case @live_action do %>
      <% :summary -> %>
        <.summary_page {assigns} />
      <% :product -> %>
        <.product_page {assigns} />
      <% :settings -> %>
        <.settings_page snapshot={@snapshot} analyst={@analyst} return_to={@return_to} />
    <% end %>

    <.onboarding_hint :if={@show_onboarding} />
    <.dialogs {assigns} />
    """
  end

  defp summary_page(assigns) do
    ~H"""
    <main class="shell page" id="page-summary">
      <div class="title-row">
        <div class="row">
          <h1 id="page-title" tabindex="-1">Сводка</h1>
          <span class="period-date">
            {Format.day_range(Sales.first_day(@period), Sales.last_day())}
          </span>
        </div>
        <.range_picker period={@period} />
      </div>
      <.totals products={@snapshot.products} period={@period} />
      <div class="overview-grid">
        <.sales_chart
          products={@snapshot.products}
          period={@period}
          mode={@chart_mode}
          cursor={@cursor}
        />
        <.attention
          :for={product <- Enum.filter(@snapshot.products, & &1.at_risk)}
          product={product}
          analyst={product_analyst(@analyst, product.id)}
          missing={missing_products(@snapshot, product.id)}
        />
        <.enough
          :if={@snapshot.totals.at_risk_count == 0}
          products={@snapshot.products}
          analyst={product_analyst(@analyst, last_received(@snapshot))}
          missing={missing_products(@snapshot, last_received(@snapshot))}
        />
      </div>
      <.catalogue products={@snapshot.products} totals={@snapshot.totals} period={@period} />
      <.journal id="journal" receipts={@snapshot.receipts} names={product_names(@snapshot)} />
    </main>
    """
  end

  defp product_page(assigns) do
    product = Enum.find(assigns.snapshot.products, &(&1.id == assigns.product_id))
    sum = Sales.period_total([product], assigns.period)

    assigns =
      assign(assigns,
        product: product,
        average: sum.sales / sum.units,
        today: Sales.offer(product, Sales.today())
      )

    ~H"""
    <main class="shell page" id={"page-" <> @product.id}>
      <.link patch="/summary" class="text-link back" id="home">
        <.icon name={:back} />К сводке
      </.link>
      <div class="sku-title new-head">
        <h1 id="page-title" tabindex="-1"><.bottle product={@product} />{@product.name}</h1>
        <div class="head-cost">
          <span>Цена сегодня <b>{Format.rub(@today.price)}</b></span>
          <span class="price-state">Без скидки</span>
          <span>В среднем за {@period} дней <b id="average-price">{Format.rub(@average)}</b></span>
        </div>
      </div>
      <.analyst_card
        product={@product}
        analyst={product_analyst(@analyst, @product.id)}
        latest_receipt={@snapshot.latest_receipt}
      />
      <.price_history product={@product} period={@period} day={@day} />
      <section class="report">
        <.totals_heading period={@period} />
        <.totals products={[@product]} period={@period} />
      </section>
      <.stock_heading product={@product} />
      <div class="product-grid">
        <.purchase product={@product} />
        <.pricing product={@product} period={@period} />
      </div>
      <.evidence product={@product} />
      <.stock_history product={@product} />
      <.platforms product={@product} period={@period} />
      <.journal
        id={"journal-" <> @product.id}
        receipts={Enum.filter(@snapshot.receipts, &(&1.product_id == @product.id))}
        names={product_names(@snapshot)}
      />
    </main>
    """
  end

  defp settings_page(assigns) do
    ~H"""
    <main class="shell page settings" id="page-settings">
      <div class="title-row">
        <div class="row">
          <h1 id="page-title" tabindex="-1">Настройки ИИ-аналитика</h1>
          <span class="period-date">Только для чтения</span>
        </div>
        <.link patch={@return_to} class="btn" id="back">Вернуться к аналитике</.link>
      </div>
      <div class="hero">
        <section class="panel block prompt">
          <h2>Системный промпт</h2>
          <div class="prompt-body">{Analyst.system_prompt()}</div>
        </section>
        <div class="stack">
          <section class="panel block" id="progress" data-state={@analyst.phase}>
            <h2>Ход анализа</h2>
            <div role="status">
              <div class="ai-job">
                <b>{(!@analyst.partial? && @analyst.receipt_product) || "Все три товара"}</b>
                <span>
                  <.analyst_mark phase={@analyst.phase} />
                  <%= cond do %>
                    <% @analyst.partial? -> %>
                      Выводы готовы по {map_size(@analyst.results)} из {length(@snapshot.products)} товаров
                    <% @analyst.phase == :ready -> %>
                      Готово · {Expim.Clock.format_datetime(@analyst.completed_at)} МСК
                    <% true -> %>
                      {@analyst.headline}
                  <% end %>
                </span>
              </div>
              <.product_job
                :for={product <- @snapshot.products}
                :if={@analyst.partial?}
                product={product}
                analyst={product_analyst(@analyst, product.id)}
              />
            </div>
          </section>
          <.last_analysis_panel snapshot={@snapshot} analysis={@snapshot.last_ready_analysis} />
          <section class="panel block">
            <dl class="info">
              <dt>Роль</dt>
              <dd>ИИ-аналитик</dd>
              <dt>Что проверяет ИИ-аналитик</dt>
              <dd>
                По каждому товару: хватит ли запаса до поставки, что влияет на спрос и что делать с заказом.
              </dd>
              <dt>Что получает ИИ-аналитик</dt>
              <dd>
                По каждому аромату передаём средние продажи в день за два периода, в том числе по площадкам, динамику по неделям, типичный день, обычную цену, цену и продажи дней со скидкой и признак сопоставимого прошлого сезона.
              </dd>
              <dt>Запас и закупки</dt>
              <dd>
                Запас на складе, размер заказа, принятое из него и остаток в пути.
              </dd>
              <dt>Прогноз</dt>
              <dd>
                Ожидаемый спрос в день до и после Нового года, а по выбранному прогнозу спрос до поставки, дефицит, остаток, число дней до нехватки и доход под риском.
              </dd>
              <dt>Когда обновляется анализ</dt>
              <dd>
                Автоматически до первого показа, при изменении продаж, запасов, поставок или прогноза и после каждой новой приёмки. После сбоя анализ можно повторить вручную: повтор запрашивает только товары без вывода. Даже если после восстановления вы приняли столько же, ИИ-аналитик оценит риск заново. Просмотр и повторная отправка той же приёмки не расходуют запросы.
              </dd>
            </dl>
            <p class="muted">
              ИИ-аналитик автоматически получает только сводные демоданные. Каждый запрос может быть платным.
            </p>
          </section>
        </div>
      </div>
    </main>
    """
  end

  defp product_job(assigns) do
    ~H"""
    <div class={["ai-job", !@analyst.result && "missing"]} data-item={@product.id}>
      <b>{@product.name}</b>
      <span>
        <.analyst_mark phase={@analyst.phase} />
        <%= cond do %>
          <% @analyst.result -> %>
            Вывод готов · {accepted_time(@analyst.result)} МСК
          <% @analyst.phase in [:waiting, :checking] -> %>
            Анализ идёт
          <% true -> %>
            {@analyst.pill}
        <% end %>
      </span>
    </div>
    """
  end

  defp dialogs(%{dialog: :help} = assigns) do
    ~H"""
    <.help_dialog />
    """
  end

  defp dialogs(%{dialog: :reset} = assigns) do
    ~H"""
    <.reset_dialog error={@reset_error} />
    """
  end

  defp dialogs(%{dialog: :breakdown, live_action: action} = assigns)
       when action in [:summary, :product] do
    {products, scope} =
      case action do
        :summary ->
          {assigns.snapshot.products, "Все товары"}

        :product ->
          product = Enum.find(assigns.snapshot.products, &(&1.id == assigns.product_id))
          {[product], product.name}
      end

    assigns = assign(assigns, scoped: products, scope: scope)

    ~H"""
    <.breakdown_dialog products={@scoped} scope={@scope} period={@period} />
    """
  end

  defp dialogs(%{dialog: dialog, live_action: :product} = assigns)
       when dialog in [:calc, :receive] do
    product = Enum.find(assigns.snapshot.products, &(&1.id == assigns.product_id))
    assigns = assign(assigns, :product, product)

    ~H"""
    <.calc_dialog :if={@dialog == :calc} product={@product} early={@early} />
    <.receive_dialog
      :if={@dialog == :receive}
      product={@product}
      qty={@qty}
      kind={@kind}
      error={@qty_error}
      operation_key={@operation_key}
    />
    """
  end

  defp dialogs(assigns) do
    ~H""
  end

  defp base_assigns do
    [
      period: Sales.default_period(),
      chart_mode: "money",
      cursor: Sales.last_day(),
      day: Sales.last_day(),
      product_id: nil,
      dialog: nil,
      qty: "",
      kind: "extra",
      qty_error: nil,
      early: "0",
      operation_key: Ecto.UUID.generate(),
      reset_error: false,
      checking_id: nil,
      onboarding_open: false,
      return_to: "/summary",
      current_action: nil,
      current_path: "/summary"
    ]
  end

  defp load_state(socket) do
    snapshot = Inventory.snapshot()

    assign(socket,
      snapshot: snapshot,
      analyst: analyst_state(snapshot, socket.assigns.checking_id)
    )
  end

  defp analyst_state(snapshot, checking_id) do
    current = snapshot.current_analysis
    job = phase(snapshot.status, current, checking_id)
    results = snapshot.results
    partial? = results != %{} and map_size(results) < length(snapshot.products)
    header = if partial? and job not in [:waiting, :checking], do: :partial, else: job

    receipt_product =
      if current && current.kind == "receipt" do
        DemoData.product(current.product_id).name
      end

    %{
      phase: header,
      job: job,
      results: results,
      partial?: partial?,
      headline: headline(job, snapshot.status, current),
      detail:
        if(receipt_product,
          do: "Анализ идёт после приёмки «#{receipt_product}».",
          else: "Готовим рекомендации."
        ),
      short: short_label(header),
      pill: pill(job),
      receipt_product: receipt_product,
      retry_id: if(Inventory.retryable?(current), do: current.id),
      completed_at: current && current.completed_at
    }
  end

  defp product_analyst(analyst, product_id) do
    case analyst.results[product_id] do
      nil ->
        Map.merge(analyst, %{phase: analyst.job, result: nil})

      result ->
        Map.merge(analyst, %{phase: :ready, result: result})
    end
  end

  defp missing_products(%{results: results}, _shown_id) when results == %{}, do: []

  defp missing_products(snapshot, shown_id) do
    Enum.reject(
      snapshot.products,
      &(&1.id == shown_id or Map.has_key?(snapshot.results, &1.id))
    )
  end

  defp phase(status, current, checking_id) when status in [:preparing, :updating] do
    if current && current.id == checking_id, do: :checking, else: :waiting
  end

  defp phase(status, _current, _checking_id), do: status

  defp headline(:waiting, status, nil), do: Inventory.status_message(status)
  defp headline(:waiting, _status, _current), do: "ИИ-аналитик сопоставляет запас со спросом"
  defp headline(:checking, _status, _current), do: "Проверяем ответ по данным"
  defp headline(:ready, _status, _current), do: "Выводы готовы"
  defp headline(_phase, status, _current), do: Inventory.status_message(status)

  defp short_label(:waiting), do: "идёт анализ"
  defp short_label(:checking), do: "проверка ответа"
  defp short_label(:ready), do: "выводы готовы"
  defp short_label(:partial), do: "выводы есть не по всем товарам"
  defp short_label(:unavailable), do: "нет ответа"
  defp short_label(:invalid), do: "ответ отклонён"
  defp short_label(:unconfigured), do: "не настроен"

  defp pill(:waiting), do: "Идёт анализ"
  defp pill(:checking), do: "Проверка ответа"
  defp pill(:ready), do: "Готово"
  defp pill(:unavailable), do: "Нет ответа"
  defp pill(:invalid), do: "Ответ отклонён"
  defp pill(:unconfigured), do: "Не настроен"

  defp last_received(%{latest_receipt: nil, products: [first | _]}), do: first.id
  defp last_received(%{latest_receipt: receipt}), do: receipt.product_id

  defp product_names(snapshot), do: Map.new(snapshot.products, &{&1.id, &1.name})

  defp default_day(product, period), do: product |> Sales.rows(period) |> Sales.default_day()

  defp day_from_date(date, period) when is_binary(date) do
    with {:ok, date} <- Date.from_iso8601(date),
         day = Date.diff(date, @demo_date),
         true <- day >= Sales.first_day(period) and day <= Sales.last_day() do
      day
    else
      _ -> nil
    end
  end

  defp day_from_date(_date, _period), do: nil

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _ -> nil
    end
  end

  defp parse_integer(value) when is_integer(value), do: value
  defp parse_integer(_value), do: nil
end
