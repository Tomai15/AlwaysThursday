# Registro de decisiones

Acá se registra cada decisión de diseño tomada durante el TP, sin importar si el código lo escribió una
persona o una IA. Sirve para estudiar y para el informe final.

Las reglas están en [`AGENTS.md`](../AGENTS.md). Cada entrada nueva va al final, con esta plantilla:

```markdown
## AAAA-MM-DD — Título corto de la decisión

- **Decidido por:** nombre del integrante (o "delegado a la IA")
- **Herramienta IA:** Claude / Codex / otra
- **Contexto:** qué se estaba haciendo
- **Opciones consideradas:** lista breve
- **Elegida:** la opción elegida
- **Motivo:** el razonamiento del humano, con sus palabras
```

---

## 2026-10-10 — Rutas de los módulos de vuelo

- **Decidido por:** integrante (el nombre no quedó dicho en el chat)
- **Herramienta IA:** Grok (Cursor)
- **Contexto:** había dos archivos vacíos, `lib/always_thursday/vuelo/vuelo.ex` y `lib/always_thursday/vuelo/supervisorVuelo.ex`, para procesos de vuelo creados a demanda.
- **Opciones consideradas:** `AlwaysThursday.Vuelo` con `AlwaysThursday.Vuelo.Supervisor`; o un módulo `AlwaysThursday.Vuelos` con `AlwaysThursday.Vuelos.Vuelo` y `AlwaysThursday.Vuelos.Supervisor`.
- **Elegida:** `AlwaysThursday.Vuelo` en `lib/always_thursday/vuelo.ex` y `AlwaysThursday.Vuelo.Supervisor` en `lib/always_thursday/vuelo/supervisor.ex`.
- **Motivo:** "Dejalo como manda la convencion asi te entiendo".
