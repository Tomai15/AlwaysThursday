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

## 2026-10-18 — Cómo se detecta que un vuelo coincide con un interés

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** definir la arquitectura entre `InteresVuelo` y `Vuelo` para notificar "apareció un vuelo que coincide con tus intereses".
- **Opciones consideradas:** (A) el vuelo avisa a todos los intereses; (B) publicador/suscriptor; (C) los intereses consultan periódicamente (polling); (D) un proceso central que hace el cruce.
- **Elegida:** B, publicador/suscriptor, más un escaneo inicial. Cada interés, al crearse, se suscribe a un tópico y además revisa los vuelos que ya existen. Cada vuelo, al crearse, publica sus datos en el tópico.
- **Motivo:** "Cuando se crea un interes de vuelo, este se suscribe a un topico que le interesa y espera que se publique algun vuelo que coincida con su config. [...] cuando se crea un interes ademas de suscribirse tiene que revisar los vuelos ya existentes que quizas alguno cumpla pero como se creo antes no vio lo publicado."

## 2026-10-18 — Mecanismo de publicador/suscriptor

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** implementar el pub/sub entre `Vuelo` (publica) e `InteresVuelo` (se suscribe).
- **Opciones consideradas:** `Registry` con `keys: :duplicate`; `:pg` de Erlang; `Phoenix.PubSub` (dependencia `phoenix_pubsub`).
- **Elegida:** `Phoenix.PubSub` (`{:phoenix_pubsub, "~> 2.1"}`), usado solo, sin el framework Phoenix.
- **Motivo:** es la solución estándar en Elixir en producción. "Si nos resuelve un patron publicar no veo porque no, total la idea del tp es que nosotros resolvamos el tema de las condiciones de carrera, el sistema distribuido cap, etc".

## 2026-10-18 — Las reservas viven dentro de `Vuelo`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** definir las abstracciones del dominio a partir de la consigna (reservas con overbooking y elección de asientos).
- **Opciones consideradas:** un proceso por reserva; las reservas como datos dentro del estado de `Vuelo`; un struct `Reserva` combinable con cualquiera de las dos.
- **Elegida:** las reservas son datos dentro del estado del proceso `Vuelo`.
- **Motivo:** "lo mas simple es tenerlo dentro de Vuelo, de esta manera ademas aprovechamos el mailbox de Vuelo y no tenemos que solucionar las coindiciones de carrera".

## 2026-10-20 — Regla de coincidencia entre interés y vuelo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** implementar el pub/sub para que un `InteresVuelo` se entere de un `Vuelo` que coincide.
- **Opciones consideradas:** fecha/mes opcionales, exactamente uno, ambos obligatorios; origen/destino obligatorios u opcionales; comparar contra salida o salida/llegada; si vienen fecha y mes, manda la fecha o tienen que coincidir ambos.
- **Elegida:** origen y destino obligatorios; fecha y mes opcionales (nil = no se mira) y, si vienen ambos, tienen que coincidir ambos; se compara contra `vuelo_fecha_salida`. La validación de "sin fecha ni mes" va en la capa de controladores. Función de coincidencia privada en `InteresVuelo`.
- **Motivo:** "Origen y destino son obligatorios porque no existe ningún vuelo que no salga de algún lado o que no vaya a algún lado. En cambio mes puede faltar si hay fecha y fecha si hay mes. Comparamos contra la salida porque una persona organiza sus vacaciones sabiendo cuándo sale el vuelo. Va en los controladores porque evitamos saturar nuestro sistema principal con validaciones que podemos cortar de raíz."

## 2026-10-20 — Representación de fechas

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** armar el tópico y comparar fechas.
- **Opciones consideradas:** `%Date{}` + tupla `{año, mes}`; `%Date{}` del día 1; strings ISO. Mes con o sin año.
- **Elegida:** `%Date{}` para fechas y `{año, mes}` para el mes (incluye el año).
- **Motivo:** "Esto podría haber sido de cualquier manera, lo decidimos así por comodidad."

## 2026-10-20 — Tópicos y mensaje del pub/sub

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** granularidad del tópico donde publica el vuelo.
- **Opciones consideradas:** `ORIGEN:DESTINO:MES`; dos tópicos (mes y fecha); un tópico global `vuelos`. Con o sin prefijo. Función del tópico pública en `Vuelo`, duplicada privada o en un módulo nuevo. Mensaje con todos los datos o solo id + fecha.
- **Elegida:** un tópico `"ORIGEN:DESTINO:AAAA-MM"` (sin prefijo), armado por una función privada duplicada en `Vuelo` e `InteresVuelo`. Mensaje `{:vuelo_creado, datos_del_vuelo}`.
- **Motivo:** Tópico granular: "no uno global para ahorrar procesamiento con filtros innecesarios". Función duplicada: "para no sobrecomplejizar el diseño". Mensaje con todos los datos: "para evitar una llamada extra".

## 2026-10-20 — Cuándo publica el vuelo y cuándo se suscribe/escanea el interés

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** evitar perder vuelos entre suscripción y escaneo, y no bloquear a quien crea los procesos.
- **Opciones consideradas:** vuelo publica en `init`, en `handle_continue` o fuera del proceso; interés suscribe/escanea en `init`, en `handle_continue` o repartido. Escaneo con `call` a todos, con valor `{origen, destino}` en el `Registry` o por una función centralizada. Dedup con `MapSet` o lista.
- **Elegida:** el vuelo publica en `handle_continue`. El interés se suscribe en `init` y escanea en `handle_continue`. El vuelo se registra con valor `{origen, destino}` y el interés filtra con `Registry.select/2`. Dedup con `MapSet` de `vuelo_id` en el estado.
- **Motivo:** Suscribirse antes de escanear: "permite no perder ningún vuelo". Dedup: "para que a la persona no le lleguen notificaciones de más". Uso de `handle_continue`: "para no bloquear al supervisor mientras se escanea".

## 2026-10-20 — Aviso al usuario

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** qué hace el interés cuando encuentra un vuelo que coincide.
- **Opciones consideradas:** avisar al `Usuario`, guardarlo en el interés, ambas; `cast`, `call` o `send`; el usuario guarda, loguea o ambas.
- **Elegida:** `call` a `Usuario.notificar_vuelo_coincidente/2`; el usuario lo guarda en su estado (`vuelos_coincidentes`) y responde `:ok`. Se consulta con `Usuario.obtener_vuelos_coincidentes/1`.
- **Motivo:** El aviso va al usuario "porque el usuario es quien realiza la comunicación con la persona, ya sea por web sockets, notificación push, etc." `call`: "porque la gracia de que haya un interés detectado es que estemos seguros que se notificó correctamente al usuario." Guardarlo: "porque el usuario tiene que poder ver el registro de sus notificaciones."

## 2026-10-20 — Ubicación del PubSub en el árbol de supervisión

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** dónde va `Phoenix.PubSub` y qué pasa si se cae.
- **Opciones consideradas:** en la raíz `:one_for_one`; raíz cambiada a `:rest_for_one`; supervisor nuevo `:rest_for_one` (con o sin los vuelos y usuarios adentro).
- **Elegida:** `AlwaysThursday.InteresVuelo.InteresVueloRootSupervisor` (`:rest_for_one`) con `AlwaysThursday.PubSub`, `InteresVueloRegistry` e `InteresVueloSupervisor`. `UsuarioRegistry` y `UsuarioSupervisor` van en la raíz antes que él; los vuelos siguen en la raíz.
- **Motivo:** Supervisor propio: "para no afectar al resto de procesos que no manejan esa lógica o no necesitan reiniciarse". Registry adentro: "necesitamos que se reinicie en caso de que se caiga el pubsub para que se vuelva a suscribir". Usuarios y vuelos afuera: "no necesitan reiniciarse".

## 2026-10-20 — Persistencia del estado de Vuelo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** surgió al hablar de qué pasa si se caen procesos.
- **Opciones consideradas:** tratarla ahora o en la etapa distribuida.
- **Elegida:** en la etapa distribuida.
- **Motivo:** "Para que sea más simple."

## 2026-10-20 — Tests del pub/sub

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** qué testear en esta etapa.
- **Opciones consideradas:** vuelo nuevo → interés existente; interés nuevo → vuelo existente; no coincide / no duplica; borrar el test hello/world.
- **Elegida:** todas.
- **Motivo:** no registrado (tomas: "esto no importa ahora").
