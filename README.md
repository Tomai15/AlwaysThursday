# AlwaysThursday

Sistema de reservas de vuelos (*Levantar vuelo*) hecho en **Elixir/OTP** para la materia
**Arquitecturas Concurrentes**. Corre como un cluster de tres nodos Elixir detrás de un balanceador
nginx, con un front en React.

## Documentación

| Archivo | Contenido |
|---|---|
| [`docs/arquitectura.md`](docs/arquitectura.md) | Qué decidimos y por qué, componentes, diagramas y limitaciones conocidas |
| [`docs/sintaxis-elixir.md`](docs/sintaxis-elixir.md) | La sintaxis de Elixir usada en el repo, con ejemplos del código |
| [`docs/AlwaysThursday.postman_collection.json`](docs/AlwaysThursday.postman_collection.json) | Colección de Postman para probar la API |
| [`AGENTS.md`](AGENTS.md) | Reglas de uso de IA: la IA propone y explica, las decisiones las toma el equipo |

## Requisitos

- **Docker Desktop** abierto y corriendo.
- Un archivo **`.env`** en la raíz, copiado de `.env.example`. Sin él, `docker compose` no arranca.
  Los mails salen por Resend (SMTP): en `SMTP_PASSWORD` va la clave de API y en `SMTP_FROM` un
  remitente del dominio verificado.
  Para usar el sistema **sin mandar mails reales**, poné `SMTP_RELAY=smtp.invalido.example`: todo
  funciona igual y el envío falla en silencio.
- Para correr los tests: **Elixir 1.20 / OTP 29** instalado localmente.

## Levantar el sistema

Desde la raíz del repo:

```sh
cp .env.example .env          # y completarlo
docker compose up --build     # levanta los 3 nodos, el balanceador y el front (la primera vez tarda varios minutos)
docker compose down           # apaga todo
```

| Qué | Dirección |
|---|---|
| Front (React + Vite) | http://localhost:5173 |
| API, a través del balanceador (round-robin entre los nodos) | http://localhost:4000/api |
| Monitoreo de carga de cada nodo | http://localhost:4000/api/monitoreo |
| Un nodo puntual | http://localhost:4001 (nodo1), 4002 (nodo2), 4003 (nodo3) |

Después de cambiar código Elixir hay que volver a correr `docker compose up --build`. Los cambios en
`frontend/` se ven solos (la página se recarga).

## Usar la API

- **Desde el front**: crear usuarios, vuelos y alertas, reservar y comprar.
- **Con Postman**: importar la colección, completar la variable `mail_usuario` y correr la carpeta
  **Flujo completo** en orden (crea usuario, alertas y vuelo, reserva y compra). La carpeta
  **Errores** muestra las respuestas 400, 404 y 409.
- La lista de endpoints y códigos de error está en [`docs/arquitectura.md`](docs/arquitectura.md#api-rest).

## Simular fallas

```sh
docker compose kill nodo1        # se cae un nodo de golpe
docker compose start nodo1       # el nodo vuelve
docker compose logs -f nodo2     # logs de un nodo (el monitor reporta la carga cada 5 s)

# Partición de red: nodo1 sigue corriendo pero queda aislado de los otros dos
docker network disconnect alwaysthursday_default alwaysthursday-nodo1-1
docker network connect alwaysthursday_default alwaysthursday-nodo1-1       # cura la partición
```

- `alwaysthursday` es el nombre de la carpeta del repo: si se clonó con otro nombre, los nombres de
  la red y del contenedor cambian (`docker network ls`, `docker ps`).
- Mientras nodo1 está aislado no se llega a él desde afuera. Para pegarle hay que entrar al
  contenedor: `docker compose exec nodo1 curl -s localhost:4001/api/monitoreo`.
- Qué hace el sistema en cada caso: puntos 5 (partición) y 6 (caída de un nodo) de
  [`docs/arquitectura.md`](docs/arquitectura.md), y
  [limitaciones conocidas](docs/arquitectura.md#limitaciones-conocidas).

## Pruebas automatizadas contra el cluster

Con el cluster levantado (`docker compose up -d --build`), desde la raíz del repo:

```sh
elixir scripts/pruebas_cluster.exs
```

Prueba el flujo completo por la API, la **sobreventa** (100 usuarios compran a la vez un vuelo de
10 asientos: tienen que venderse exactamente 10) y la **caída de cada nodo** (lo mata con
`docker compose kill`, verifica que el vuelo sigue con su reserva y su compra, y lo vuelve a
levantar). Imprime ✔/✘ por verificación y termina con código 1 si algo falla. Tarda unos minutos y
la primera vez descarga la librería Req.

Desde el front, la página **Monitoreo** (http://localhost:5173) muestra cada nodo y se actualiza
cada 5 s. Tiene dos botones: **Generar carga** (2.000 consultas, 50 a la vez) y **Probar
sobreventa** (lo mismo que el script, sin las caídas).

Los usuarios de prueba usan `delivered@resend.dev`, la dirección de prueba de Resend: cada
sobreventa manda unos 100 mails simulados que cuentan para el cupo de la cuenta.

## Tests

```sh
mix deps.get
mix test
```

Los tests no mandan mails (usan un adaptador simulado) y no necesitan el `.env`.
