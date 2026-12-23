defmodule ExpimWeb.DashboardLive do
  use Phoenix.LiveView

  import Phoenix.Component
  import ExpimWeb.Components

  alias Expim.{Analyst, Clock, DemoData, Format, Inventory}

  @impl true
  def mount(_params, session, socket) do
    token = session["session_token"]

    if session["authenticated"] == true and is_binary(token) do
      if connected?(socket) do
        Phoenix.PubSub.subscribe(Expim.PubSub, Inventory.topic())
        ExpimWeb.Auth.subscribe_session(token)
      end

      socket =
        socket
        |> assign(:session_token, token)
        |> assign(base_assigns())
        |> load_state()

      {:ok, socket}
    else
      {:ok, redirect(socket, to: "/login")}
    end
  end

  @impl true
  def handle_params(params, _uri, socket) do
    action = socket.assigns.live_action
    previous_action = socket.assigns.current_action
    previous_path = socket.assigns.current_path

    case action do
      :summary ->
        socket =
          socket
          |> assign(
            product_id: nil,
            show_reset: false,
            reset_error: false,
            current_action: :summary,
            current_path: "/summary"
          )
          |> load_state()

        {:noreply, socket}

      :settings ->
        return_to =
          if previous_action in [nil, :settings] do
            socket.assigns.return_to || "/summary"
          else
            previous_path
          end

        socket =
          socket
          |> assign(
            show_reset: false,
            reset_error: false,
            return_to: return_to,
            current_action: :settings,
            current_path: "/settings"
          )
          |> load_state()

        {:noreply, socket}

      :product ->
        product_id = params["id"]

        if DemoData.product(product_id) do
          socket =
            if previous_action == :settings do
              assign(socket, product_id: product_id)
            else
              assign(socket,
                product_id: product_id,
                day: 27,
                qty: "",
                qty_error: nil,
                receipt_confirmation: nil,
                receipt_confirmation_key: nil,
                operation_key: Ecto.UUID.generate()
              )
            end

          socket =
            socket
            |> assign(
              current_action: :product,
              current_path: "/products/" <> product_id
            )
            |> load_state()

          {:noreply, socket}
        else
          {:noreply, push_navigate(socket, to: "/summary")}
        end
    end
  end

  @impl true
  def handle_event("set_day", %{"day" => day}, socket) do
    case Integer.parse(to_string(day)) do
      {value, ""} when value in 0..27 -> {:noreply, assign(socket, :day, value)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("receipt_changed", %{"qty" => qty} = params, socket) do
    socket =
      socket
      |> assign(
        qty: qty,
        qty_error: nil,
        receipt_confirmation: nil,
        receipt_confirmation_key: nil
      )

    socket =
      case params["operation_key"] do
        key when is_binary(key) and key != "" -> assign(socket, :operation_key, key)
        _ -> socket
      end

    {:noreply, socket}
  end

  def handle_event("receipt_submit", params, socket) do
    qty = Map.get(params, "qty", socket.assigns.qty)
    operation_key = Map.get(params, "operation_key", socket.assigns.operation_key)

    case parse_quantity(qty) do
      {:ok, quantity} ->
        case Inventory.create_receipt(socket.assigns.product_id, quantity, operation_key) do
          {:ok, %{receipt: receipt}} ->
            socket =
              socket
              |> assign(
                qty: "",
                qty_error: nil,
                receipt_confirmation: "На склад принято #{Format.int(receipt.qty)} шт.",
                receipt_confirmation_key: receipt.operation_key,
                operation_key: Ecto.UUID.generate()
              )
              |> load_state()

            {:noreply, socket}

          {:error, :storage} ->
            {:noreply,
             assign(socket,
               qty: qty,
               qty_error: "Приёмка не сохранена. Попробуйте ещё раз."
             )}

          {:error, _reason} ->
            {:noreply,
             assign(socket,
               qty: qty,
               qty_error: "Введите целое число штук больше нуля."
             )}
        end

      :error ->
        {:noreply,
         assign(socket,
           qty: qty,
           qty_error: "Введите целое число штук больше нуля."
         )}
    end
  end

  def handle_event("open_reset", _params, socket) do
    {:noreply, assign(socket, show_reset: true, reset_error: false)}
  end

  def handle_event("cancel_reset", _params, socket) do
    {:noreply, assign(socket, show_reset: false, reset_error: false)}
  end

  def handle_event("confirm_reset", _params, socket) do
    case Inventory.restore_demo() do
      {:ok, _result} ->
        socket =
          socket
          |> assign(
            show_reset: false,
            reset_error: false,
            receipt_confirmation: nil,
            receipt_confirmation_key: nil,
            qty: "",
            qty_error: nil,
            day: 27,
            operation_key: Ecto.UUID.generate()
          )
          |> load_state()

        {:noreply, socket}

      {:error, :storage} ->
        {:noreply, assign(socket, reset_error: true)}
    end
  end

  def handle_event("logout", _params, socket) do
    ExpimWeb.Auth.revoke_session(socket.assigns.session_token)
    {:noreply, redirect(socket, to: "/logout")}
  end

  @impl true
  def handle_info({:inventory_changed}, socket) do
    {:noreply, load_state(socket)}
  end

  def handle_info({:session_closed, token}, socket) do
    if token == socket.assigns.session_token do
      {:noreply, redirect(socket, to: "/logout")}
    else
      {:noreply, socket}
    end
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <.header
      settings={@live_action == :settings}
      show_restore={@live_action == :summary}
      return_to={@return_to}
    />

    <%= if @live_action == :summary do %>
      <.summary_view snapshot={@snapshot} />
    <% end %>

    <%= if @live_action == :product do %>
      <.product_view
        snapshot={@snapshot}
        product_id={@product_id}
        day={@day}
        qty={@qty}
        qty_error={@qty_error}
        receipt_confirmation={@receipt_confirmation}
        operation_key={@operation_key}
      />
    <% end %>

    <%= if @live_action == :settings do %>
      <.settings_view snapshot={@snapshot} />
    <% end %>

    <%= if @show_reset do %>
      <dialog
        id="reset-dialog"
        phx-hook="ResetDialog"
        aria-labelledby="question"
        aria-describedby="warning"
      >
        <div class="dialog-head">
          <h2 id="question">Восстановить демоданные?</h2>
        </div>
        <div class="dialog-body">
          <p id="warning">
            Остатки вернутся к исходным значениям. Журнал внеплановых приёмок очистится.
          </p>
          <div :if={@reset_error} role="alert" class="notice error">
            <.icon name={:warn} />Демоданные не изменились. Попробуйте ещё раз.
          </div>
        </div>
        <div class="dialog-actions">
          <button type="button" class="btn" id="cancel-reset" phx-click="cancel_reset">Отмена</button>
          <button type="button" class="btn primary" id="confirm-reset" phx-click="confirm_reset">Восстановить</button>
        </div>
      </dialog>
    <% end %>
    """
  end

  defp summary_view(assigns) do
    assigns =
      assigns
      |> assign(:products_at_risk, Enum.filter(assigns.snapshot.products, & &1.at_risk))

    ~H"""
    <main class="workspace overview">
      <h1 tabindex="-1">Сводка</h1>
      <div class="summary">
        <div class="metric">
          <span>Продано за 28 дней</span>
          <strong>
            {Format.int(@snapshot.totals.sold_current)} шт.
            <small>{@snapshot.totals.change_pct}</small>
          </strong>
          <p>
            С 25.11 по 22.12 против {Format.int(@snapshot.totals.sold_previous)} шт. с 28.10 по 24.11
          </p>
        </div>
        <div class="metric">
          <span>На складе</span>
          <strong>{Format.int(@snapshot.totals.stock)} шт.</strong>
        </div>
        <div class="metric">
          <span>Товаров под риском</span>
          <strong>{@snapshot.totals.at_risk_count} из {@snapshot.totals.products_count}</strong>
        </div>
      </div>

      <div id="attention">
        <.link
          :for={product <- @products_at_risk}
          patch={"/products/#{product.id}"}
          class="panel attention"
          data-item={product.id}
        >
          <span class="attention-name">
            <.bottle product={product} />{product.name}
          </span>
          <span class="amount">
            <span class="muted">Маржинальный доход под риском</span>
            <strong>{Format.int(product.selected.risk)} ₽</strong>
          </span>
          <span class="comment">
            <b>Комментарий ИИ-аналитика</b>
            <span aria-live="polite">{card_comment(@snapshot, product)}</span>
          </span>
          <.icon name={:arrow} />
        </.link>
      </div>

      <div class="panel table-wrap">
        <table class="data-table catalog">
          <thead>
            <tr>
              <th scope="col">Товар</th>
              <th scope="col">Продано за 28 дней</th>
              <th scope="col">Изменение</th>
              <th scope="col">На складе</th>
              <th scope="col">Спрос до поставки</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={product <- @snapshot.products}>
              <td data-label="Товар">
                <.link patch={"/products/#{product.id}"} class="product" data-item={product.id}>
                  <.bottle product={product} />{product.name}
                  <span :if={product.at_risk} class="badge warning">Под риском</span>
                  <span class="chevron"><.icon name={:next} /></span>
                </.link>
              </td>
              <td data-label="Продано за 28 дней">
                {Format.int(product.stats.current_total)} шт.
              </td>
              <td data-label="Изменение">{product.stats.change_pct}</td>
              <td data-label="На складе">{Format.int(product.stock)} шт.</td>
              <td data-label="Спрос до поставки">
                {Format.int(product.selected.demand)} шт.
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <section class="journal">
        <h3><.icon name={:log} />Журнал приёмок</h3>
        <div class="panel table-wrap">
          <%= if @snapshot.receipts == [] do %>
            <div class="empty"><.icon name={:box} />Приёмок пока нет.</div>
          <% else %>
            <table class="data-table entries">
              <thead>
                <tr>
                  <th scope="col">Дата и время</th>
                  <th scope="col">Товар</th>
                  <th scope="col">Принято, шт.</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={receipt <- @snapshot.receipts}>
                  <td data-label="Дата и время">
                    <time>{Clock.format_journal(receipt.inserted_at)}</time>
                  </td>
                  <td data-label="Товар">{product_name(receipt.product_id)}</td>
                  <td data-label="Принято, шт.">
                    <b class="added">+{Format.int(receipt.qty)} шт.</b>
                  </td>
                </tr>
              </tbody>
            </table>
          <% end %>
        </div>
      </section>
    </main>
    """
  end

  defp product_view(assigns) do
    snapshot = assigns.snapshot
    product = Enum.find(snapshot.products, &(&1.id == assigns.product_id))
    verdict = product && Inventory.result_for(snapshot, product.id)
    current = snapshot.current_analysis
    latest = snapshot.latest_receipt

    show_caption =
      verdict != nil and current != nil and current.kind == "receipt" and
        current.status == "ready" and
        latest != nil and latest.product_id == product.id

    assigns =
      assigns
      |> assign(:snapshot, snapshot)
      |> assign(:product, product)
      |> assign(:verdict, verdict)
      |> assign(:current, current)
      |> assign(:latest_receipt, latest)
      |> assign(:show_caption, show_caption)

    ~H"""
    <main class="workspace">
      <div class="page-heading">
        <.link patch="/summary" class="btn" id="home"><.icon name={:arrow} />К сводке</.link>
      </div>
      <h1 class="row" tabindex="-1"><.bottle product={@product} />{@product.name}</h1>

      <section class="detail">
        <section class="review panel">
          <div role="status" aria-atomic="true">
            <div :if={@receipt_confirmation} class="notice success">
              <.icon name={:check} />{@receipt_confirmation}
            </div>
            <div class="decision">
              <%= if @verdict do %>
                <div class="advice">
                  <div :if={@show_caption} class="eyebrow">Вердикт ИИ-аналитика после приёмки</div>
                  <div :if={@show_caption} class="muted">
                    {@product.name} · +{Format.int(@latest_receipt.qty)} шт. · На складе {Format.int(
                      @product.stock
                    )} шт. · Анализ от {Clock.format_datetime(@current.completed_at)} МСК
                  </div>
                  <div class={["verdict", if(@product.at_risk, do: "warn", else: "good")]}>
                    <.icon name={if @product.at_risk, do: :warn, else: :check} />
                    {@verdict["verdict"]}
                  </div>
                  <div class="facts">
                    <div class="fact">
                      <span>Основание</span>
                      <div>{@verdict["basis"]}</div>
                    </div>
                    <div class="fact">
                      <span>Действие</span>
                      <div><b>{@verdict["action"]}</b></div>
                    </div>
                    <div class="fact">
                      <span>Что может измениться</span>
                      <div>{@verdict["changes"]}</div>
                    </div>
                  </div>
                </div>
              <% else %>
                <%= if @snapshot.status in [:preparing, :updating] do %>
                  <.status_notice kind={:loading} text={decision_message(@snapshot, @product)} />
                <% else %>
                  <.status_notice kind={:error} text={Inventory.status_message(@snapshot.status)} />
                <% end %>
              <% end %>
            </div>
          </div>
          <.forecast_section product={@product} status={@snapshot.status} />
        </section>

        <div class="stack">
          <.purchases_section
            product={@product}
            latest_receipt={@latest_receipt}
            status={@snapshot.status}
          />

          <form
            class="panel block"
            id="receipt"
            phx-change="receipt_changed"
            phx-submit="receipt_submit"
          >
            <h3><.icon name={:box} />Внеплановая приёмка</h3>
            <div class="action">
              <label class="field">
                <span>Количество, шт.</span>
                <input
                  id="qty"
                  name="qty"
                  class="input"
                  inputmode="numeric"
                  autocomplete="off"
                  value={@qty}
                  aria-describedby="error"
                  aria-invalid={@qty_error && "true"}
                />
              </label>
              <button class="btn primary" type="submit">Принять на склад</button>
            </div>
            <input type="hidden" name="operation_key" value={@operation_key} />
            <div id="error" role="alert" class={@qty_error && "field-error"}>{@qty_error}</div>
          </form>
        </div>

        <.sales_section product={@product} day={@day} />
      </section>
    </main>
    """
  end

  defp settings_view(assigns) do
    ~H"""
    <main class="workspace settings">
      <div class="page-heading">
        <h1>Настройки ИИ-аналитика</h1>
        <span class="muted">Только для чтения</span>
      </div>
      <div class="hero">
        <section class="panel block prompt">
          <h2>Системный промпт</h2>
          <div class="prompt-body">{Analyst.system_prompt()}</div>
        </section>
        <div class="stack">
          <.last_analysis_panel snapshot={@snapshot} analysis={@snapshot.last_ready_analysis} />
          <section class="panel block">
            <dl class="info">
              <dt>Роль</dt>
              <dd>ИИ-аналитик</dd>
              <dt>Приоритеты</dt>
              <dd>
                Сначала ближайшая нехватка товара и маржа под риском. Затем лишний запас и неопределённость прогноза.
              </dd>
              <dt>Что получает ИИ-аналитик</dt>
              <dd>
                По каждому аромату передаём продажи по площадкам за два периода, динамику по неделям, типичный день, акции и сравнение с прошлым сезоном.
              </dd>
              <dt>Запас и закупки</dt>
              <dd>
                Остатки, даты и объёмы заказов и поступлений, подтверждённые сроки, условия переноса.
              </dd>
              <dt>Прогноз</dt>
              <dd>
                Спрос по каждому сценарию, ожидаемый остаток, дата и объём дефицита, маржа с единицы и доход под риском.
              </dd>
              <dt>Когда обновляется анализ</dt>
              <dd>
                Автоматически до первого показа, при изменении продаж, запасов, поставок или прогноза и после каждой новой приёмки. Даже если после восстановления вы приняли столько же, ИИ-аналитик оценит риск заново. Просмотр и повторная отправка той же приёмки не расходуют запросы.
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

  defp base_assigns do
    [
      day: 27,
      product_id: nil,
      qty: "",
      qty_error: nil,
      receipt_confirmation: nil,
      receipt_confirmation_key: nil,
      operation_key: Ecto.UUID.generate(),
      show_reset: false,
      reset_error: false,
      return_to: "/summary",
      current_action: nil,
      current_path: "/summary"
    ]
  end

  defp load_state(socket) do
    snapshot = Inventory.snapshot()
    socket = assign(socket, :snapshot, snapshot)
    confirmation_key = socket.assigns[:receipt_confirmation_key]

    if is_binary(confirmation_key) and
         not Enum.any?(snapshot.receipts, &(&1.operation_key == confirmation_key)) do
      assign(socket, receipt_confirmation: nil, receipt_confirmation_key: nil)
    else
      socket
    end
  end

  defp parse_quantity(value) when is_binary(value) do
    trimmed = String.trim(value)

    if Regex.match?(~r/^\d+$/u, trimmed) do
      quantity = String.to_integer(trimmed)
      if quantity > 0, do: {:ok, quantity}, else: :error
    else
      :error
    end
  end

  defp parse_quantity(_), do: :error

  defp product_name(product_id) do
    case DemoData.product(product_id) do
      nil -> product_id
      product -> product.name
    end
  end

  defp card_comment(snapshot, product) do
    case snapshot.status do
      :ready ->
        case Inventory.result_for(snapshot, product.id) do
          %{"summary_comment" => comment} when is_binary(comment) and comment != "" -> comment
          _ -> Inventory.status_message(:invalid)
        end

      :preparing ->
        "Готовим рекомендации."

      :updating ->
        "Обновляем рекомендацию."

      status ->
        Inventory.status_message(status)
    end
  end

  defp decision_message(snapshot, product) do
    case snapshot.status do
      :preparing ->
        "Готовим рекомендации."

      :updating ->
        latest = snapshot.latest_receipt
        current = snapshot.current_analysis

        if latest != nil and latest.product_id == product.id and current != nil and
             current.kind == "receipt" do
          "ИИ-аналитик заново оценивает риск до поставки. На складе #{Format.int(product.stock)} шт."
        else
          "Обновляем рекомендации."
        end

      status ->
        Inventory.status_message(status)
    end
  end
end
