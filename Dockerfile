# Imagen de un nodo del cluster. Corre la app en dev con `mix phx.server`, igual que local.
# El código se copia en la imagen: después de cambiarlo hay que reconstruir (`docker compose build`).
# Versión exacta, la misma que se usó local (Elixir 1.20.4 / OTP 29).
FROM elixir:1.20.4-otp-29

WORKDIR /app
ENV MIX_ENV=dev

RUN mix local.hex --force && mix local.rebar --force

# Primero las dependencias: mientras mix.exs y mix.lock no cambien, Docker reusa esta capa y no las
# vuelve a bajar ni a compilar.
COPY mix.exs mix.lock ./
COPY config config
RUN mix deps.get && mix deps.compile

COPY lib lib
RUN mix compile

# NOMBRE_NODO y COOKIE_ERLANG los define docker-compose.yml. Con --sname el nodo se llama
# NOMBRE_NODO@hostname, y el hostname de cada contenedor es su NOMBRE_NODO (nodo1@nodo1, ...).
CMD ["sh", "-c", "elixir --sname \"$NOMBRE_NODO\" --cookie \"$COOKIE_ERLANG\" -S mix phx.server"]
