defmodule ExpimWeb.Layouts do
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="ru">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <title>EXPIM Control</title>
        <link rel="icon" href="data:," />
        <link rel="stylesheet" href="/assets/css/app.css" />
      </head>
      <body>
        {@inner_content}
        <script src="/assets/js/vendor/phoenix.min.js">
        </script>
        <script src="/assets/js/vendor/phoenix_live_view.min.js">
        </script>
        <script src="/assets/js/vendor/phoenix_html.js">
        </script>
        <script src="/assets/js/app.js">
        </script>
      </body>
    </html>
    """
  end
end

defmodule ExpimWeb.ErrorHTML do
  use Phoenix.Component

  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
