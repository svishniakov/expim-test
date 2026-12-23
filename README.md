# EXPIM Control

EXPIM Control — приложение на Phoenix LiveView 1.8 и LiveView 1.2 для владельца трёх ароматов: сводка продаж и риска, страницы товаров с прогнозом и приёмкой, журнал приёмок, настройки ИИ-аналитика и фоновый анализ через HTTP API модели. Данные хранятся в одном файле SQLite на постоянном томе.

## Запуск релиза

Образ релиза собирается из `Dockerfile` и работает одним контейнером. В приложении нет двойника API и заготовленных ответов модели.

```sh
docker build -t expim-app .

docker run --name expim-app \
  --label bb.thread="$BB_THREAD_ID" \
  --memory=512m \
  -p 127.0.0.1:4000:4000 \
  -v expim_data:/data \
  -e SECRET_KEY_BASE="$(openssl rand -hex 64)" \
  -e EXPIM_LOGIN=oper \
  -e EXPIM_PASSWORD='<пароль>' \
  -e EXPIM_API_KEY='<ключ API>' \
  expim-app
```

Переменные окружения:

| Переменная | Назначение |
| --- | --- |
| `SECRET_KEY_BASE` | Обязательный секрет подписи сессий в production. В репозиторий и образ не входит. |
| `EXPIM_LOGIN`, `EXPIM_PASSWORD` | Логин и пароль единственного пользователя. Если не заданы, вход недоступен. |
| `EXPIM_API_KEY` | Ключ API ИИ-аналитика. Без него приложение запускается и показывает состояние «ИИ-аналитик не настроен», запросы не отправляются. |
| `EXPIM_API_BASE_URL` | Базовый адрес API, по умолчанию `https://api.deepseek.com`. Приложение вызывает `<адрес>/chat/completions`. |
| `DATABASE_PATH` | Путь к файлу SQLite, по умолчанию `/data/expim.db`. Каталог создаётся при запуске. |
| `PORT` | Порт HTTP-сервера, по умолчанию `4000`. |
| `EXPIM_API_TIMEOUT_MS` | Общий предел ожидания запроса к модели в миллисекундах, по умолчанию `120000` (120 секунд). Учитывает и пустые строки от сервера. |
| `EXPIM_TEST_FAULT` | Только для локальной проверки состояний сбоя: `receipt_write` или `restore_write`. В обычной эксплуатации не задаётся. |

Миграции SQLite выполняются автоматически при старте приложения. Для обновления на новом образе сначала остановите старый контейнер, затем запустите новый с тем же томом `/data`: так исключается одновременная работа двух экземпляров с одним файлом SQLite. Категорию тома `/data` должен иметь право записи пользователя контейнера (`nobody`, uid 65534 в образе).

Вход защищён на HTTP-запросах и при подключении LiveView. Выход закрывает все открытые вкладки этой сессии. Состояние (остатки, журнал, готовый анализ) сохраняется при обновлении страницы, повторном входе и перезапуске с тем же томом.

## Двойник API для QA

Двойник живёт только в цели `check` (каталог `test/`), в релиз не попадает. Он запускается отдельным контейнером из образа `expim-test/check:<ветка>`.

```sh
# сборка цели check (тесты и двойник внутри)
DOCKER_HOST=unix:///run/user/1000/docker.sock BUILDX_GIT_LABELS=1 \
  docker build --target check --label bb.thread="$BB_THREAD_ID" \
  -t expim-test/check:my-branch .

# запуск двойника в отдельном контейнере
docker run --name expim-double --label bb.thread="$BB_THREAD_ID" \
  -p 127.0.0.1:4010:4010 expim-test/check:my-branch \
  mix run --no-start test/double/server
```

Приложение направляется на двойник через `-e EXPIM_API_BASE_URL=http://<адрес-двойника>:4010` и любой непустой `EXPIM_API_KEY` (значение ключа в теле запроса не используется двойником и не сохраняется в отчётах).

Управление двойником (HTTP, порт 4010):

- `GET /__health` — проверка доступности.
- `GET /__requests` (и `GET /__stats`) — `count`, `completed` и список тел запросов в формате JSON.
- `POST /__reset` — очистить счётчик и историю, вернуть режим `correct`.
- `GET /__mode` — текущий режим.
- `POST /__mode?mode=<режим>&delay_ms=<мс>&field=<поле>&values=<значения>` — задать режим (параметры можно передать и JSON-телом). Режимы:
  - `correct` — верный ответ по переданной сводке;
  - `delay` — задержать верный ответ на `delay_ms`;
  - `drip` — отправлять пустые строки каждые 100 мс в течение `delay_ms`, проверяя общий предел 120 секунд;
  - `error` — HTTP 500;
  - `disconnect` — оборвать соединение;
  - `empty`, `empty_content` — пустой ответ;
  - `truncated`, `incomplete` — обрезанный и неполный JSON;
  - `bad_verdict`, `bad_action_kind`, `bad_number`, `bad_date`, `bad_structured_number` — неверный вердикт, признак действия, число или дата;
  - `substitution` (или `substitution_comment`, `substitution_action`, `substitution_basis`) — верные структурные поля, но подмена в тексте числами и сроком другого сценария; `field=comment|action|basis`, `values=both|qty|date` позволяют подменить оба значения или только одно.

Пример:

```sh
curl -sS -X POST "http://127.0.0.1:4010/__mode?mode=substitution&field=comment&values=qty"
curl -sS "http://127.0.0.1:4010/__requests"
```

## Проверки

Обязательные команды выполняются из корня репозитория на чистом дереве (каждая отдельным вызовом):

```sh
DOCKER_HOST=unix:///run/user/1000/docker.sock BUILDX_GIT_LABELS=1 docker build --target check --label bb.thread=$BB_THREAD_ID -t expim-test/check:$(git branch --show-current | tr '[:upper:]/' '[:lower:]-') .
DOCKER_HOST=unix:///run/user/1000/docker.sock docker run --label bb.thread=$BB_THREAD_ID expim-test/check:$(git branch --show-current | tr '[:upper:]/' '[:lower:]-') mix format --check-formatted
DOCKER_HOST=unix:///run/user/1000/docker.sock docker run --label bb.thread=$BB_THREAD_ID expim-test/check:$(git branch --show-current | tr '[:upper:]/' '[:lower:]-') mix test
DOCKER_HOST=unix:///run/user/1000/docker.sock BUILDX_GIT_LABELS=1 docker build --label bb.thread=$BB_THREAD_ID -t expim-test/app:$(git branch --show-current | tr '[:upper:]/' '[:lower:]-') .
```

Тесты (`test/`) запускают ExUnit с временной SQLite и встроенным двойником API; они покрывают расчёты, граничные приёмки, доступ, LiveView-экраны, все состояния ИИ-аналитика, строгую проверку ответа, восстановление, повторные операции и запоздалые ответы.

## Устройство

- `lib/expim/demo_data.ex`, `lib/expim/forecast.ex`, `lib/expim/inventory.ex` — неизменный срез демоданных, чистая функция прогноза, приёмки и восстановление в транзакциях SQLite.
- `lib/expim/analyst*.ex` — системный промпт из одного источника, фоновый запуск, HTTP-клиент с общим пределом времени, проверка JSON и чисел/дат.
- `lib/expim_web/` — вход, единый LiveView трёх экранов, компоненты и разметка.
- `priv/repo/migrations/` — таблицы приёмок и анализов; уникальный ключ операции защищает от дублей.
- `priv/static/` — стили и знак из `storybook/expim.html`, шрифт Inter и лицензия `Inter-LICENSE.txt`.

Секреты (пароль, ключ API, `SECRET_KEY_BASE`) задаются только окружением. В репозитории, образе релиза и логах их нет. Релиз запускается без Erlang distribution, случайный файл cookie в образ не входит. Выход закрывает вкладки сессии и отзывает её токен. Живая проверка с реальным API модели в этот этап не входит и выполняется отдельно.
