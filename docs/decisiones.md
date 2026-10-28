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

## 2026-10-21 — Framework para la API REST

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** exponer el sistema por una API REST que llame a los procesos existentes (`Vuelo`, `Usuario`, `InteresVuelo`).
- **Opciones consideradas:** Plug + Bandit con `Plug.Router` (estilo Flask); Phoenix en modo API.
- **Elegida:** Phoenix en modo API (sin HTML, assets ni base de datos).
- **Motivo:** "Separarlo en capas le da menos acoplamiento y es más entendible."

## 2026-10-21 — Integración de Phoenix, servidor HTTP y JSON

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** agregar Phoenix a un proyecto `mix` que ya existe.
- **Opciones consideradas:** generar un proyecto con `mix phx.new` y migrar el código, o agregar Phoenix a mano; Bandit o Cowboy; `JSON` de Elixir o `Jason`.
- **Elegida:** Phoenix agregado a mano, con Bandit como servidor HTTP y el módulo `JSON` de Elixir.
- **Motivo:** pendiente.

## 2026-10-21 — Ubicación del Endpoint en el árbol y puerto

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** dónde se levanta el servidor HTTP.
- **Opciones consideradas:** último hijo de la raíz; otra posición o un supervisor propio. Puerto 4000 u otro, fijo o configurable.
- **Elegida:** `AlwaysThursdayWeb.Endpoint` como último hijo de la raíz, en el puerto 4000.
- **Motivo:** pendiente.

## 2026-10-21 — Estructura de la capa web y configuración

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** organizar los módulos web y la configuración del proyecto.
- **Opciones consideradas:** `AlwaysThursdayWeb.*` en `lib/always_thursday_web/` o `AlwaysThursday.Web.*`; `config/` completa (`config.exs`, `dev.exs`, `test.exs`, `prod.exs`, `runtime.exs`) o solo `config.exs`.
- **Elegida:** `AlwaysThursdayWeb.*` en `lib/always_thursday_web/` y `config/` completa.
- **Motivo:** pendiente.

## 2026-10-21 — Los controladores llaman a una fachada

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** qué llama la capa web para operar sobre el sistema.
- **Opciones consideradas:** una fachada; los supervisores y procesos directamente.
- **Elegida:** fachada en el módulo `AlwaysThursday`.
- **Motivo:** pendiente.

## 2026-10-21 — Rutas y plugs de la API

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** armar el `Router` y el `Endpoint`.
- **Opciones consideradas:** rutas con o sin prefijo `/api`; plugs del generador de Phoenix o solo los que se usan.
- **Elegida:** prefijo `/api` y los mismos plugs que el generador (`CodeReloader` en dev, `RequestId`, `Telemetry`, `Parsers`, `MethodOverride`, `Head`, `Session`).
- **Motivo:** pendiente.

## 2026-10-21 — Alta, consulta y baja de intereses a través de `Usuario`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `Usuario.agregar_interes_vuelo/1`, `eliminar_interes_vuelo/1` y `obtener_intereses_vuelos/1` no tenían handlers y tiraban abajo al proceso.
- **Opciones consideradas:** que el interés lo cree el `Usuario` o la fachada; guardar los intereses en el estado del `Usuario` o consultar el `InteresVueloRegistry` (valor `usuario_id`); id enviado por el cliente o generado por el sistema; baja con `DynamicSupervisor.terminate_child/2` o con `GenServer.stop/1`.
- **Elegida:** lo crea el `Usuario`; los intereses de un usuario se obtienen consultando el `InteresVueloRegistry`; el id lo genera el sistema; la baja se hace con `DynamicSupervisor.terminate_child/2`.
- **Motivo:** pendiente.

## 2026-10-21 — Detalle de la API de intereses en `Usuario`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** implementar lo decidido en "Alta, consulta y baja de intereses a través de `Usuario`".
- **Opciones consideradas:** id con `System.unique_integer`, bytes de `:crypto` o UUID (`uniq`, `elixir_uuid`, `Ecto.UUID`; v4 o v7); `call` o `cast` para agregar/eliminar; consulta a través del proceso `Usuario` o directa al registry; devolver ids o datos; datos desde el valor del registry o con un `call` a cada interés; verificar o no que el interés sea del usuario al eliminar.
- **Elegida:** UUID v7 con la dependencia `uniq`. `agregar_interes_vuelo` y `eliminar_interes_vuelo` son `call`. `obtener_intereses_vuelos` es un `call` al `Usuario`, que consulta el registry y devuelve los datos de cada interés. Cada `InteresVuelo` se registra con el valor `%{usuario_id, lugar_origen, lugar_destino, fecha_interes, mes_interes}`. Al eliminar se verifica que el interés sea del usuario; si no, `{:error, :no_encontrado}`.
- **Motivo:** pendiente.

## 2026-10-25 — La baja de un interés no es instantánea para las consultas

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** después de `DynamicSupervisor.terminate_child/2`, el `InteresVueloRegistry` borra la entrada de forma asíncrona (cuando procesa el `EXIT`), así que una consulta inmediata puede devolver el interés borrado.
- **Opciones consideradas:** aceptar la consistencia eventual; filtrar procesos muertos con `Process.alive?/1` en la consulta; que el interés se desregistre solo antes de terminar.
- **Elegida:** aceptar la consistencia eventual, dejando un aviso en `Usuario.eliminar_interes_vuelo/1`. El test espera a que la entrada desaparezca.
- **Motivo:** "Aceptemos que puede pasar, con un aviso que no es instantaneo."

## 2026-10-25 — Endpoints de la API

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** definir qué expone la API REST.
- **Opciones consideradas:** solo `POST /api/usuarios`, `POST /api/vuelos`, `GET /api/vuelos/:id`, `POST /api/usuarios/:id/intereses` y `GET /api/usuarios/:id/vuelos_coincidentes`; o además listar y borrar intereses.
- **Elegida:** solo esos 5 endpoints.
- **Motivo:** "No entiendo para que queremos mas."

## 2026-10-25 — Ids de usuarios y vuelos generados por el sistema

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `start_usuario/1` y `start_vuelo/1` reciben el id desde afuera.
- **Opciones consideradas:** id enviado por el cliente; generado por el sistema (UUID v7, como los intereses); distinto según la entidad.
- **Elegida:** generado por el sistema, UUID v7.
- **Motivo:** "Me suena rarisimo que un id lo decida el cliente."

## 2026-10-25 — Usuario o vuelo inexistente en la API

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** un `GenServer.call` a un nombre `:via` no registrado hace un exit `{:noproc, _}` que mata al proceso del request.
- **Opciones consideradas:** let it crash (500); verificar con `Registry.lookup` en la fachada (404); capturar `{:noproc, _}` con `catch :exit` (404).
- **Elegida:** let it crash; el cliente recibe un 500.
- **Motivo:** "Asumamos que puede dar un 500, en el peor de los casos lo arreglamos despues."

## 2026-10-25 — Formato del JSON de la API

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** JSON no tiene fechas ni tuplas; hay que convertir en los controladores.
- **Opciones consideradas:** nombres de campos iguales a los internos o cortos; mes como string `"2026-03"` u objeto `{"anio", "mes"}`.
- **Elegida:** los mismos nombres que internamente (`vuelo_origen`, `lugar_destino`, …); fechas y horas en ISO (`"2026-03-15"`, `"10:00:00"`); mes como string `"AAAA-MM"`, parseado por nosotros.
- **Motivo:** nombres: "No entiendo para que hariamos tanto quilombo". Mes: "que el laburo lo hagamos nosotros".

## 2026-10-25 — Validaciones en los controladores

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** qué valida la capa web antes de llamar a la fachada.
- **Opciones consideradas:** solo campos obligatorios y formatos; además reglas de negocio. Código 400, 422 o ambos. Cuerpo `{"errors": {"campo": "mensaje"}}` o `{"error": "mensaje"}`.
- **Elegida:** campos obligatorios, formatos y todas las reglas de negocio propuestas: llegada posterior a la salida (fecha + hora), asientos enteros `>= 0`, origen distinto de destino, textos no vacíos, y en el interés la fecha dentro del mes si vienen ambos. Responde 400 con `{"errors": {"campo": "mensaje"}}` juntando todos los errores.
- **Motivo:** "Todo ese laburo evita que llegue a nuestro backend posta." / "validemos todas las que se puedan" / cuerpo "lo mas detallado posible".

## 2026-10-25 — Estructura de los controladores

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** cómo se declaran los controladores y cómo arman la respuesta.
- **Opciones consideradas:** módulo `AlwaysThursdayWeb` con macros o `use Phoenix.Controller` en cada uno; módulos `*JSON` o `json(conn, mapa)` en el controlador.
- **Elegida:** `use Phoenix.Controller, formats: [:json]` en cada controlador y `json(conn, mapa)` directo.
- **Motivo:** "Quiero entender el codigo" / "para que se entienda el codigo metemos el json ahi".

## 2026-10-25 — Respuestas exitosas de la API

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** qué devuelven los endpoints cuando todo sale bien.
- **Opciones consideradas:** `201` con el recurso creado, `201` solo con el id, o `200`.
- **Elegida:** los POST responden `201` con el recurso creado (el usuario solo tiene id); los GET, `200`.
- **Motivo:** "Lo mas detallado posible."

## 2026-10-25 — Dónde se genera el id de usuarios y vuelos

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con ids generados por el sistema, falta definir quién los genera.
- **Opciones consideradas:** la fachada (y los supervisores siguen recibiendo el id); los supervisores.
- **Elegida:** los supervisores: `UsuarioSupervisor.start_usuario/0` y `Vuelo.Supervisor.start_vuelo/1` (sin `vuelo_id`) generan un UUID v7 y devuelven `{:ok, id}`.
- **Motivo:** "Lo elegimos ahi porque si posteriormente algun servicio interno necesita crear algo, el supervisor debe tener esa logica ya que es el orquestador."

## 2026-10-25 — Nombres de la fachada y los controladores

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** API de la fachada `AlwaysThursday` y controladores web.
- **Opciones consideradas:** los nombres propuestos o cambiarlos.
- **Elegida:** fachada `crear_usuario/0`, `crear_vuelo/1`, `obtener_vuelo/1`, `agregar_interes/2`, `obtener_vuelos_coincidentes/1` (se borró `hello/0`); controladores `UsuarioController` y `VueloController`.
- **Motivo:** "Estan bien los nombres."

## 2026-10-27 — Todos los GenServer exponen una API del cliente

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `Usuario` encapsulaba sus mensajes en funciones públicas, pero `Vuelo` no: la fachada e `InteresVuelo` le mandaban `:get_status` directamente.
- **Opciones consideradas:** dejarlo así; agregar una función de API en `Vuelo`.
- **Elegida:** `Vuelo.obtener_datos/1`, que recibe el `vuelo_id` y busca el proceso con `:via`, igual que `Usuario`. La fachada e `InteresVuelo` la usan; el escaneo de `InteresVuelo` pasa a obtener ids del registry en vez de pids. La convención quedó escrita en `AGENTS.md` ("Convención de procesos").
- **Motivo:** "Así queda todo igual y no tenemos distintas convenciones."
