# AlwaysThursday

Trabajo práctico de la materia **Arquitecturas Concurrentes**, en Elixir/OTP.

## Uso de IA

Se puede usar IA (Claude, Codex, etc.) para escribir código, con una regla central:
**todas las decisiones las toma un humano**. La IA tiene que consultar cada decisión, explicar las opciones
con sus pros y contras sin recomendar ninguna, y esperar la respuesta antes de implementar.

- Reglas completas: [`AGENTS.md`](AGENTS.md). Codex lo lee automáticamente, y Claude Code lo lee a través de `CLAUDE.md`.
- Decisiones tomadas: [`docs/decisiones.md`](docs/decisiones.md).
- [Diagramas de despliegue y supervisión](docs/arquitectura.md) y [recorrido de un aviso de oferta, desde la coincidencia hasta la confirmación](docs/arquitectura.md#avisos-de-oferta-y-recuperación).
- Trabajo en curso (distribución, para retomar): [`docs/distribucion-en-curso.md`](docs/distribucion-en-curso.md).

## Desarrollo

```sh
mix deps.get
mix test
mix format
```

## Correr el cluster (Docker)

El sistema corre como un cluster de tres nodos, uno por contenedor. Hace falta Docker y el `.env`
con las variables del mail (ver `.env.example`). Para las ofertas, los tres nodos deben usar
la misma cuenta de Resend por SMTP. En `SMTP_PASSWORD` va la clave de API de Resend y en
`SMTP_FROM` un remitente del dominio verificado. Los tests usan un adaptador simulado.

```sh
docker compose up --build    # levanta nodo1, nodo2, nodo3 y el balanceador
docker compose stop nodo2    # apaga un nodo (tolerancia a fallos)
docker compose start nodo2   # lo vuelve a levantar
docker compose down          # apaga todo
```

La API se usa a través del **balanceador** (nginx, round-robin) en `localhost:4000`, que es a donde
apunta el front: si un nodo se cae, reparte entre los que quedan. Para pegarle a un nodo puntual, cada
uno expone la API en su puerto: `localhost:4001` (nodo1), `4002` (nodo2) y `4003` (nodo3).
Después de cambiar el código hay que reconstruir la imagen (`docker compose build`).
