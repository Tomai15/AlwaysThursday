# AlwaysThursday

Trabajo práctico de la materia **Arquitecturas Concurrentes**, en Elixir/OTP.

## Uso de IA

Se puede usar IA (Claude, Codex, etc.) para escribir código, con una regla central:
**todas las decisiones las toma un humano**. La IA tiene que consultar cada decisión, explicar las opciones
con sus pros y contras sin recomendar ninguna, y esperar la respuesta antes de implementar.

- Reglas completas: [`AGENTS.md`](AGENTS.md). Codex lo lee automáticamente, y Claude Code lo lee a través de `CLAUDE.md`.
- Decisiones tomadas: [`docs/decisiones.md`](docs/decisiones.md).
- Trabajo en curso (distribución, para retomar): [`docs/distribucion-en-curso.md`](docs/distribucion-en-curso.md).

## Desarrollo

```sh
mix deps.get
mix test
mix format
```
