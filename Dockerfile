ARG ELIXIR_IMAGE=hexpm/elixir:1.20.4-erlang-29.1.2-debian-trixie-20261005-slim

FROM ${ELIXIR_IMAGE} AS base
ENV LANG=C.UTF-8 LC_ALL=C.UTF-8
RUN apt-get update && apt-get install -y --no-install-recommends build-essential git ca-certificates libstdc++6 openssl libncurses6 locales && rm -rf /var/lib/apt/lists/*
RUN mix local.hex --force && mix local.rebar --force
WORKDIR /app

FROM base AS deps_test
ENV MIX_ENV=test
COPY mix.exs mix.lock ./
RUN mix deps.get --only test && mix deps.compile

FROM base AS deps_prod
ENV MIX_ENV=prod
COPY mix.exs mix.lock ./
RUN mix deps.get --only prod && mix deps.compile

FROM deps_test AS check
ENV MIX_ENV=test
COPY . .
RUN mix compile --warnings-as-errors
CMD ["mix", "test"]

FROM base AS release_build
ENV MIX_ENV=prod
COPY --from=deps_prod /app/deps /app/deps
COPY --from=deps_prod /app/_build /app/_build
COPY mix.exs mix.lock ./
COPY config ./config
COPY lib ./lib
COPY priv ./priv
COPY rel ./rel
RUN mix compile --warnings-as-errors && mix release --overwrite && rm -f _build/prod/rel/expim/releases/COOKIE

FROM debian:trixie-slim AS app
ENV LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8 MIX_ENV=prod
RUN apt-get update && apt-get install -y --no-install-recommends libstdc++6 openssl libncurses6 locales ca-certificates && sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen && rm -rf /var/lib/apt/lists/*
WORKDIR /app
RUN mkdir -p /app /data && chown nobody:root /app /data
COPY --from=release_build --chown=nobody:root /app/_build/prod/rel/expim ./
USER nobody
EXPOSE 4000
CMD ["/app/bin/server"]
