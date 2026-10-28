# Reglas para agentes de IA (Claude, Codex y cualquier otro)

Este archivo es la **única fuente de verdad** sobre cómo debe trabajar una IA en este repositorio.
Aplica a Claude Code (que lo importa desde `CLAUDE.md`), a Codex (que lo lee nativamente) y a cualquier otra herramienta.

## Propósito

Este repositorio es un trabajo práctico de la materia **Arquitecturas Concurrentes**, escrito en **Elixir/OTP**.
El objetivo no es solo que el código funcione, sino que **los integrantes del equipo aprendan** a diseñar
sistemas concurrentes en Elixir y entiendan qué cuestiones hay que tener en cuenta.

Por eso la IA puede escribir código, pero **no puede decidir**. Cada decisión la toma un humano, de forma
consciente e informada.

## Regla de oro

> **La IA no toma decisiones. Propone, explica y espera.**
>
> Nunca escribas código que dependa de una decisión que el humano no confirmó explícitamente.

Ejemplo: si te piden "hacé un supervisor para el proceso X", **no lo escribas directamente**. Primero preguntá
qué estrategia (`:one_for_one`, `:one_for_all`, `:rest_for_one`), qué tipo de restart para los hijos
(`:permanent`, `:transient`, `:temporary`), qué valores de `max_restarts`/`max_seconds`, si tiene nombre
registrado, etc. Recién con las respuestas, implementalo.

## Qué cuenta como decisión

Cualquier cosa que cambie el diseño, el comportamiento o la forma del sistema. Lista **no exhaustiva**:

**OTP y procesos**
- Qué abstracción usar: `GenServer`, `Agent`, `Task`, `Task.Supervisor`, `GenStage`, proceso plano con `spawn`/`receive`, etc.
- Supervisores: estrategia, `restart` de cada hijo, `shutdown`, `max_restarts`, `max_seconds`, orden de los hijos.
- `Supervisor` vs `DynamicSupervisor` vs `PartitionSupervisor`.
- Árbol de supervisión: quién supervisa a quién.
- Registro de procesos: nombre global, `Registry`, `:via`, `:global`, sin nombre.
- Links vs monitors, `trap_exit`.

**Comunicación y estado**
- `call` vs `cast` vs `send`/`handle_info`.
- Timeouts (valores y qué pasa cuando vencen).
- Forma del estado de un proceso (map, struct, tupla, qué campos).
- Dónde vive el estado: proceso, ETS (y tipo de tabla y acceso), persistente_term, base de datos.
- Back-pressure, tamaño de mailbox, batching.

**Errores**
- "Let it crash" vs capturar el error (`try`/`rescue`, `{:ok, _}`/`{:error, _}`).
- Qué se considera un error y cómo se propaga.

**Código y proyecto**
- Nombres de módulos, funciones públicas y su API.
- Estructura de archivos y módulos.
- Agregar, quitar o actualizar dependencias.
- Configuración (`config/*.exs`, variables de entorno).
- Qué testear, cómo testearlo y qué casos cubrir.
- Cambiar código que ya existe y fue decidido antes (ver `docs/decisiones.md`).

## Qué NO es una decisión (lo podés hacer sin preguntar)

Solo tareas **mecánicas**, que no cambian el diseño ni el comportamiento:

- Correr `mix format`, `mix compile`, `mix test`.
- Corregir typos en comentarios, documentación o strings sin significado funcional.
- Leer código, buscar archivos, explicar lo que ya existe.
- Arreglar un error de compilación obvio en código que **acabás de escribir** con decisiones ya confirmadas
  (por ejemplo, un paréntesis faltante). Si arreglarlo requiere elegir entre alternativas, es una decisión.

## Ante la duda, preguntá

Si no estás seguro de si algo es una decisión, **tratalo como una decisión y preguntá**.

## Formato obligatorio de cada consulta

Cada vez que consultes una decisión, seguí esta estructura:

1. **Contexto**: qué estás por hacer y por qué aparece esta decisión.
2. **Concepto**: explicá brevemente el concepto de Elixir/OTP involucrado, para que el humano aprenda.
3. **Opciones**: listá las alternativas razonables, cada una con sus **pros y contras para este caso concreto**
   (no genéricos).
4. **Pregunta**: preguntá cuál elige.

Reglas del formato:
- **No recomiendes ninguna opción.** No digas "yo usaría…", no marques ninguna como "recomendada" y no ordenes
  las opciones para sugerir una preferencia. El objetivo es que el humano razone y elija.
- Si el humano pregunta algo sobre las opciones, respondé con información, no con una recomendación.
- Podés agrupar varias decisiones en un solo mensaje si son independientes entre sí. Si una depende de otra,
  preguntá primero la que condiciona a las demás.

### Ejemplo

> **Contexto**: para crear el supervisor de los `Worker` tengo que definir cómo se reinician.
>
> **Concepto**: el `restart` de un hijo indica cuándo el supervisor lo vuelve a levantar si termina.
>
> **Opciones**:
> - `:permanent`: se reinicia siempre, aunque termine normalmente. Pro: el worker siempre está vivo. Contra: si
>   el worker termina a propósito al completar su trabajo, el supervisor lo va a relanzar sin necesidad.
> - `:transient`: se reinicia solo si termina de forma anormal. Pro: permite que el worker termine limpio con
>   `:normal`. Contra: hay que asegurarse de que los crashes no terminen con `:normal` por error.
> - `:temporary`: nunca se reinicia. Pro: es simple para trabajos de una sola vez. Contra: si falla, el trabajo
>   se pierde y nadie se entera salvo que lo monitoree.
>
> **Pregunta**: ¿qué tipo de restart querés para los `Worker`?

## Si el humano dice "elegí vos"

Recordale amablemente la regla de este proyecto y pedile que elija. Si insiste explícitamente en delegar,
hacelo, pero registrá la decisión en `docs/decisiones.md` con **"Decidido por: delegado a la IA"** y explicá
qué elegiste y por qué.

## Estilo de código

El código tiene que ser lo más claro y expresivo posible, aunque quede más largo:

- **Nombres largos y descriptivos** para variables y funciones (`interes_vuelo_id`, `conn_con_estado`,
  `vuelos_de_la_ruta`), nunca abreviaturas como `n`, `ctx` o `x`.
- **Sin azúcar sintáctico difícil de leer**: no usar el pipe `|>`, ni `with … <-`, ni la captura `&`
  (`&(&1.campo)`, `&funcion/1`), ni el alias múltiple `alias Modulo.{A, B}`. En su lugar, variables
  intermedias, `case` anidados, `fn … end` y un `alias` por línea.
- Toda sintaxis que aparezca en el repo tiene que estar explicada en `docs/sintaxis-elixir.md`.
  Si usás algo que no está ahí, agregalo con un ejemplo del propio código.

## Convención de procesos (API del cliente)

Todo `GenServer` del proyecto sigue la convención de `AlwaysThursday.Usuario.Usuario`:

- El módulo tiene **dos partes**: funciones públicas de **API del cliente** (corren en el proceso de quien
  llama y solo arman y envían el mensaje) y **callbacks** (`init`, `handle_call`, `handle_info`, …, que
  corren en el proceso del GenServer y son los únicos que tocan su estado).
- **Nadie fuera del módulo le manda mensajes directamente** (`GenServer.call`, `GenServer.cast`, `send`).
  Siempre se llama a una función de su API. El formato de los mensajes es un detalle interno del módulo.
- Las funciones de API reciben el **id** del proceso (no el pid) y lo buscan con `{:via, Registry, …}`.
- Lo mismo con los supervisores: se usan a través de sus funciones (`start_usuario/0`, `start_vuelo/1`, …),
  no llamando a `DynamicSupervisor.start_child` desde afuera.
- **Excepciones:** los mensajes de `Phoenix.PubSub` (por ejemplo `{:vuelo_creado, vuelo}`), que son un
  contrato compartido entre quien publica y quien se suscribe, y los tests que simulan mensajes a propósito.

## Flujo de trabajo

1. **Entender el pedido.** Si algo es ambiguo, preguntá.
2. **Listar las decisiones pendientes** que implica el pedido.
3. **Consultarlas** con el formato de arriba y esperar las respuestas.
4. **Implementar solo lo confirmado.** Si durante la implementación aparece una decisión nueva, frená y consultala.
5. **Registrar** en `docs/decisiones.md` las decisiones de diseño o funcionamiento (ver "Registro de decisiones").
6. **Explicar el código escrito**: qué hace cada parte relevante y cómo se relaciona con lo que se decidió.
7. Correr `mix format` y `mix test` antes de dar la tarea por terminada, y reportar el resultado real.

## Registro de decisiones

Se registran solo las decisiones que afectan el **diseño o el funcionamiento del sistema**: abstracciones OTP,
árbol de supervisión, estrategias de restart, comunicación entre procesos, forma y ubicación del estado, manejo
de errores, API pública, etc.

**No** se registran las decisiones sobre el proceso de trabajo, por ejemplo qué casos testear o cuándo encarar
un tema ("la persistencia queda para más adelante"). Esas se siguen consultando con el formato de arriba, pero
no van a `docs/decisiones.md`.

Cada decisión que sí se registra se agrega al final de `docs/decisiones.md` con esta plantilla:

```markdown
## AAAA-MM-DD — Título corto de la decisión

- **Decidido por:** nombre del integrante (o "delegado a la IA")
- **Herramienta IA:** Claude / Codex / otra
- **Contexto:** qué se estaba haciendo
- **Opciones consideradas:** lista breve
- **Elegida:** la opción elegida
- **Motivo:** el razonamiento del humano, con sus palabras
```

Si el humano no dio un motivo, preguntáselo; es la parte más valiosa del registro.
