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

## 2026-11-03 — Librería de mail: Swoosh con adapter SMTP

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** avisar por mail cuando un vuelo coincide con un interés, usando una casilla que ya tienen.
- **Opciones consideradas:** `gen_smtp` solo; Swoosh con `Swoosh.Adapters.SMTP`; Swoosh con `Swoosh.Adapters.Mua`; Bamboo con `bamboo_smtp`; Bamboo con `bamboo_mua`; `Mua` y `mail` sin Swoosh ni Bamboo; Mailman.
- **Elegida:** Swoosh con `Swoosh.Adapters.SMTP` (dependencia `gen_smtp`).
- **Motivo:** pendiente.

## 2026-11-03 — El Usuario encarga el mail y no espera al SMTP

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** el aviso no puede bloquear al `Usuario` ni al `InteresVuelo` mientras el mail sale.
- **Opciones consideradas:** `Task.Supervisor` sin esperar; `Task.start` linkeado al `Usuario`; `Task.async` y `await` adentro del `call`; un `GenServer` enviador con `cast`.
- **Elegida:** un supervisor de envíos arranca un proceso por mail. El `Usuario` lo encarga y le responde `:ok` al interés en ese momento. Ese `:ok` significa que el envío quedó encargado, no que el SMTP ya contestó.
- **Motivo:** "el task hasta que no envie el mail no tiene que morir. si o si tiene que salir ese mail."

## 2026-11-03 — Reintento: el proceso termina con error y un DynamicSupervisor lo levanta

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** el mail tiene que salir sí o sí, y un `Task.Supervisor` no reinicia a sus hijos.
- **Opciones consideradas:** `Task.Supervisor` y el task reintenta adentro hasta el `{:ok, _}`; un proceso por mail que sale con error y un `DynamicSupervisor` con `:transient` lo levanta; reintento adentro y además `:transient` si crashea.
- **Elegida:** la segunda. Si `deliver/1` falla, el proceso termina con error y el supervisor lo vuelve a arrancar. Si el mail sale, termina con `:normal` y no se vuelve a levantar.
- **Motivo:** pendiente.

## 2026-11-03 — Presupuesto de reinicios del supervisor de envíos

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** un `DynamicSupervisor` cuenta los reinicios de todos sus hijos juntos. Sin una espera, un SMTP caído agota el default (3 en 5 segundos) y puede tirar abajo todos los envíos.
- **Opciones consideradas:** un solo supervisor, sin espera, 3 reinicios en 5 segundos; un solo supervisor, espera de 60 segundos y 100 reinicios en 10 segundos; un supervisor por mail, espera de 60 segundos y 10 reinicios en 1 hora.
- **Elegida:** un solo `DynamicSupervisor`. Después de un `{:error, _}`, el proceso espera 60 segundos y recién ahí sale con error. Presupuesto: 100 reinicios en 10 segundos.
- **Motivo:** pendiente.

## 2026-11-03 — El envío es un Task

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** el hijo del supervisor tiene que arrancar con los datos del mail en el child spec, y declarar `restart: :transient` (el default de un `GenServer` es `:permanent` y el de un `Task` es `:temporary`).
- **Opciones consideradas:** un `GenServer`; un `Task` colgado del `DynamicSupervisor`.
- **Elegida:** un `Task`, con `restart: :transient` escrito en el child spec.
- **Motivo:** pendiente.

## 2026-11-03 — El supervisor de envíos cuelga de la raíz

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** si el presupuesto de reinicios se pasa, el supervisor de envíos se muere y el padre decide a quién más reinicia.
- **Opciones consideradas:** hijo de la raíz, antes del `Endpoint`; adentro de `InteresVueloRootSupervisor`; pasar la raíz a `:rest_for_one`.
- **Elegida:** hijo de la raíz `:one_for_one`, antes del `Endpoint`. Si se cae, se pierden los envíos en curso y el resto del sistema sigue.
- **Motivo:** pendiente.

## 2026-11-03 — Módulos del envío

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** nombrar el supervisor y decir dónde vive la función que corre el `Task`.
- **Opciones consideradas:** solo `AlwaysThursday.EnvioMail.EnvioMailSupervisor` con el `Task` en el mismo módulo; ese supervisor más `AlwaysThursday.EnvioMail.EnvioMail`; `AlwaysThursday.SupervisorEnviosMail` con el `Task` en el mismo módulo.
- **Elegida:** `AlwaysThursday.EnvioMail.EnvioMailSupervisor` (`start_envio/1`) y `AlwaysThursday.EnvioMail.EnvioMail`.
- **Motivo:** pendiente.

## 2026-11-03 — Texto del mail

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** qué ve la persona cuando un vuelo coincide con su interés.
- **Opciones consideradas:** texto con origen, destino, fecha de salida, hora de salida y nombre; texto con todos los campos del vuelo; texto y HTML.
- **Elegida:** solo texto. Asunto: `Apareció un vuelo que coincide con tu interés`. Cuerpo, una línea por dato, en ISO: origen, destino, fecha de salida, hora de salida y `vuelo_nombre`.
- **Motivo:** pendiente.

## 2026-11-03 — Dónde vive la configuración SMTP

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** relay, puerto, usuario, contraseña y dirección `from` de la casilla.
- **Opciones consideradas:** variables de entorno en `runtime.exs` para dev y prod, y `Swoosh.Adapters.Test` en test; la casilla escrita en `dev.exs`; SMTP solo en prod y `Swoosh.Adapters.Local` en dev.
- **Elegida:** la primera. Si falta `SMTP_RELAY`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD` o `SMTP_FROM`, la app no arranca. Autenticación `auth: :always`.
- **Motivo:** pendiente.

## 2026-11-03 — Cifrado SMTP

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** el puerto no dice si la conexión es STARTTLS o SSL implícito.
- **Opciones consideradas:** variable `SMTP_TLS` con `starttls` o `ssl`; STARTTLS fijo; SSL fijo.
- **Elegida:** `SMTP_TLS`, obligatoria. `starttls` es `tls: :always` y `ssl: false`. `ssl` es `ssl: true`. Si falta o tiene otro valor, la app no arranca.
- **Motivo:** pendiente.

## 2026-11-03 — Argumentos de `start_envio/1`

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** el `Task` solo puede usar lo que viaja en el child spec, también en el restart.
- **Opciones consideradas:** solo los campos del mail más `mail_usuario`; `mail_usuario` y el mapa completo del vuelo.
- **Elegida:** solo `mail_usuario`, `vuelo_nombre`, `vuelo_origen`, `vuelo_destino`, `vuelo_fecha_salida` y `vuelo_hora_salida`.
- **Motivo:** pendiente.

## 2026-11-03 — Una excepción al enviar no espera

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** `deliver/1` puede devolver `{:error, _}` o tirar una excepción. Sin la espera de 60 segundos, los reinicios pueden agotar el presupuesto de 100 en 10 segundos.
- **Opciones consideradas:** `{:error, _}` y excepción esperan 60 segundos; solo `{:error, _}` espera y la excepción mata al `Task` al toque.
- **Elegida:** la segunda.
- **Motivo:** "ese caso es de los menos. No creo que pase tanto"

## 2026-11-03 — Módulo mailer de Swoosh

- **Decidido por:** tomas
- **Herramienta IA:** Grok
- **Contexto:** el módulo que hace `deliver/1` es el que nombra la config del adapter.
- **Opciones consideradas:** `AlwaysThursday.EnvioMail.Mailer`; `AlwaysThursday.Mailer`.
- **Elegida:** `AlwaysThursday.EnvioMail.Mailer`.
- **Motivo:** pendiente.

## 2026-11-07 — Si no se puede encargar el mail, el interés crashea

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** si `EnvioMailSupervisor.start_envio/1` falla, `Usuario` responde `{:error, motivo}` y `InteresVuelo` hace `:ok = Usuario.notificar_vuelo_coincidente(...)`.
- **Opciones consideradas:** dejar el match y que el interés crashee; que `InteresVuelo` haga `case` y no marque el vuelo como notificado; que crashee el `Usuario` en lugar de responder error.
- **Elegida:** dejarlo como está. El interés crashea con `MatchError`; como es `:permanent`, `InteresVueloSupervisor` lo vuelve a levantar, se re-suscribe y re-escanea los vuelos de su ruta.
- **Motivo:** pendiente.

## 2026-11-07 — Se borran stop_usuario, get_usuario y get_usuario_pid

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** las tres funciones de `UsuarioSupervisor` no funcionaban (llamaban a `Usuario.get_pid/1`, que no existe) y nadie las usaba.
- **Opciones consideradas:** borrarlas; arreglarlas con `Registry.lookup`; arreglar solo `stop_usuario/1`.
- **Elegida:** borrarlas. Queda `get_usuarios/0`.
- **Motivo:** pendiente.

## 2026-11-07 — Qué es una reserva

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** modelar reservar y comprar. La consigna permite reservar más de lo que entra en el avión y pedir varios asientos de distintos tipos ("2 ventanas + 1 pasillo").
- **Opciones consideradas:** la reserva no dice cantidad y se define al comprar; la reserva fija la cantidad y la compra dice el tipo de cada uno; una reserva es un solo asiento.
- **Elegida:** la reserva no dice cantidad: reservar es anotarse y no ocupa asiento. La cantidad y los tipos se definen al comprar. Cada usuario puede tener una sola reserva por vuelo.
- **Motivo:** pendiente.

## 2026-11-07 — Los asientos siguen siendo contadores por tipo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al comprar hay que validar disponibilidad y descontar asientos.
- **Opciones consideradas:** contadores por tipo (ventana, pasillo, centro); asientos concretos con identificador ("12A").
- **Elegida:** contadores por tipo. Comprar resta de cada contador; el pasaje no tiene número de asiento.
- **Motivo:** "mantengamos la simplicidad, el enunciado no dice que tenga que aparecer el asiento exacto".

## 2026-11-07 — El tiempo de oferta se informa como duración

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la aerolínea tiene que informar el tiempo de oferta al publicar el vuelo.
- **Opciones consideradas:** una duración que empieza a contar al crear el vuelo; un momento absoluto de fin.
- **Elegida:** una duración.
- **Motivo:** pendiente.

## 2026-11-07 — Fin de la oferta con Process.send_after y momento de fin en el estado

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el vuelo tiene que cerrarse solo al vencer la oferta. Una referencia de `Process.send_after` no se puede guardar ni restaurar; el dato sí.
- **Opciones consideradas:** `send_after` y guardar solo la duración; `send_after` y guardar `vuelo_fin_oferta`, recalculando lo que falta al iniciar; un proceso aparte para el timer; sin timer, chequeando en cada mensaje.
- **Elegida:** `Process.send_after` desde el propio `Vuelo` y el estado guarda `vuelo_fin_oferta` (UTC). Al iniciar se calcula cuánto falta; si ya venció, se cierra.
- **Motivo:** pendiente.

## 2026-11-07 — "Cualquiera" se resuelve al azar

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la consigna permite pedir un asiento sin preferencia, "con posibilidad a que toque asientos entre dos asientos".
- **Opciones consideradas:** orden fijo de tipos; el tipo con más asientos libres; al azar entre los tipos con lugar.
- **Elegida:** al azar entre los tipos que tienen lugar.
- **Motivo:** pendiente.

## 2026-11-07 — Compra sin lugar: todo o nada y la reserva sigue

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el caso del usuario A de la consigna: pide un tipo que ya no tiene lugar.
- **Opciones consideradas:** rechazar y mantener la reserva; rechazar y cancelar la reserva. Con varios asientos: todo o nada; comprar lo que hay.
- **Elegida:** si algún asiento pedido no está disponible, se rechaza la compra entera y la reserva sigue activa para volver a elegir.
- **Motivo:** "es lo que pide la consigna".

## 2026-11-07 — Reservar y comprar son call al Vuelo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la API tiene que poder responder en el momento si la reserva o la compra salió.
- **Opciones consideradas:** `call` para las dos; `call` para comprar y `cast` para reservar; `cast` para las dos y avisar después.
- **Elegida:** `call` para las dos, con el timeout por defecto (5 s). Si en la práctica no alcanza, se sube.
- **Motivo:** pendiente.

## 2026-11-07 — vuelo_fin_oferta se calcula en el init

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al reiniciar un hijo, el supervisor le pasa los argumentos originales. Calcularlo en `init` hace que un reinicio vuelva a contar desde cero.
- **Opciones consideradas:** calcularlo en `VueloSupervisor.start_vuelo/1` y pasarlo en los argumentos; calcularlo en `init`.
- **Elegida:** en `init`. Hasta que haya respaldo del estado, un reinicio extiende la oferta.
- **Motivo:** pendiente.

## 2026-11-07 — Duración de la oferta en minutos

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** nombre y unidad del campo que manda la aerolínea.
- **Opciones consideradas:** `vuelo_tiempo_oferta_segundos`; `vuelo_tiempo_oferta_minutos`.
- **Elegida:** `vuelo_tiempo_oferta_minutos`.
- **Motivo:** pendiente.

## 2026-11-07 — El Vuelo termina al cerrarse

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** qué pasa con el proceso cuando vence la oferta o se venden todos los asientos.
- **Opciones consideradas:** sigue vivo con `estado: :cerrado`; termina con `:normal`.
- **Elegida:** termina con `:normal` y sale del Registry, así no se lo puede alertar ni reservar. Su `restart` pasa a `:transient` para que el supervisor no lo vuelva a levantar.
- **Motivo:** pendiente.

## 2026-11-07 — Al cerrar se avisa solo a las reservas canceladas, vía Usuario con cast

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la consigna pide notificar a quienes reservaron cuando el vuelo cierra. El `Vuelo` tiene los `usuario_id`; el mail vive en el `Usuario`.
- **Opciones consideradas:** destinatarios: todos los que reservaron o solo los cancelados. Camino: `Vuelo` → `Usuario` → envío, o `Vuelo` → envío directo con el mail en la reserva. `call` o `cast`.
- **Elegida:** solo las reservas sin compra (las que se cancelan). El `Vuelo` le hace `cast` a cada `Usuario`, que encarga el mail.
- **Motivo:** pendiente.

## 2026-11-07 — Mail de compra confirmada, disparado por el Vuelo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la consigna deja a criterio del grupo los avisos de reservas finalizadas.
- **Opciones consideradas:** mail al comprar o solo la respuesta de la API. Si hay mail: lo dispara el `Vuelo` (`cast` al `Usuario`) o la fachada después del `call`.
- **Elegida:** mail al comprar. Lo dispara el `Vuelo` con `cast` al `Usuario`, igual que el cierre.
- **Motivo:** pendiente.

## 2026-11-07 — Vuelo inexistente en la API: 404 verificando el Registry (reabre la del 2026-10-25)

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** como el `Vuelo` termina al cerrarse, un vuelo inexistente pasa a ser el caso normal después del cierre (el usuario A del ejemplo), no un caso raro.
- **Opciones consideradas:** dejar el 500; la fachada verifica con `Registry.lookup` y devuelve 404; capturar `{:noproc, _}` con `catch :exit`.
- **Elegida:** la fachada verifica con `Registry.lookup` y devuelve 404. Si el vuelo cierra justo entre el lookup y el `call`, ese request da 500.
- **Motivo:** pendiente.

## 2026-11-07 — API de reservas

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** endpoints para reservar y comprar.
- **Opciones consideradas:** rutas bajo el vuelo o bajo el usuario; body de compra con cantidades por tipo o lista de asientos; errores del dominio con 409 para todos, 404 + 409, o 422; validar el usuario al reservar: no validar, la fachada con `Registry.lookup`, o el `Vuelo` llamando al `Usuario`.
- **Elegida:** `POST /api/vuelos/:vuelo_id/reservas` con `{"usuario_id": …}` y `POST /api/vuelos/:vuelo_id/reservas/:usuario_id/compra` con `{"ventana": n, "pasillo": n, "centro": n, "cualquiera": n}` (los que faltan valen 0). Reserva duplicada, compra sin reserva, compra repetida y compra sin lugar responden 409 con `{"errors": {"motivo": …}}`. La fachada verifica con `Registry.lookup` que el usuario exista antes de reservar.
- **Motivo:** pendiente.

## 2026-11-07 — El Usuario arma el mail y el envío solo envía (reabre "Argumentos de start_envio/1")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** se suman dos mails (compra confirmada y reserva cancelada) al de vuelo coincidente.
- **Opciones consideradas:** un campo `tipo_mail` y `EnvioMail` arma cada texto; el `Usuario` arma el `%Swoosh.Email{}` y `start_envio/1` lo recibe armado; un módulo por tipo de mail.
- **Elegida:** el `Usuario` arma el `%Swoosh.Email{}` (remitente, destinatario, asunto y cuerpo). `EnvioMailSupervisor.start_envio/1` recibe ese mail y `EnvioMail` solo lo envía y reintenta.
- **Motivo:** "prefiero que el envío de mails quede desacoplado."

## 2026-11-07 — Textos de los mails de compra y cancelación

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** qué ve la persona cuando compra o cuando se le cancela la reserva.
- **Opciones consideradas:** la propuesta de abajo, o cambiarla.
- **Elegida:** compra: asunto `Compra confirmada: vuelo <nombre>`; cuerpo con vuelo, origen, destino, fecha y hora de salida y los asientos asignados por tipo. Cancelación: asunto `Tu reserva fue cancelada: vuelo <nombre>`; cuerpo con el motivo (`Venció el tiempo de oferta` o `Se vendieron todos los asientos`) y los datos del vuelo.
- **Motivo:** pendiente.

## 2026-11-07 — El Usuario guarda sus compras confirmadas y reservas canceladas

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** hoy el `Usuario` guarda `vuelos_coincidentes` como registro de sus avisos.
- **Opciones consideradas:** guardar dos listas más en el estado; solo encargar el mail.
- **Elegida:** el estado suma `compras_confirmadas` y `reservas_canceladas`.
- **Motivo:** pendiente.

## 2026-11-07 — Reservas y compras en un solo mapa del Vuelo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** forma del estado del `Vuelo` para reservas y compras.
- **Opciones consideradas:** un mapa `reservas: %{usuario_id => nil | asientos}`; dos estructuras (`reservas_pendientes` y `compras`).
- **Elegida:** `reservas: %{usuario_id => nil | %{ventana: n, pasillo: n, centro: n}}`, donde `nil` es reservada sin comprar. Se suman `vuelo_tiempo_oferta_minutos` y `vuelo_fin_oferta`.
- **Motivo:** pendiente.

## 2026-11-07 — Nombres de la API de reservas y ReservaController

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** funciones nuevas en `Vuelo`, `Usuario` y la fachada, y dónde van las acciones web.
- **Opciones consideradas:** los nombres propuestos; las acciones en `VueloController` o en un `ReservaController` nuevo.
- **Elegida:** `Vuelo.reservar/2` (`:ok` o `{:error, :reserva_existente}`), `Vuelo.comprar/3` (`{:ok, asientos_asignados}` o `{:error, :sin_reserva | :compra_existente | {:sin_lugar, tipos_faltantes}}`), `Usuario.notificar_compra_confirmada/2` y `Usuario.notificar_reserva_cancelada/2` (`cast`), y en la fachada `reservar_vuelo/2` y `comprar_asientos/3`. La compra exitosa responde los asientos asignados. Las acciones van en `ReservaController`.
- **Motivo:** pendiente.

## 2026-11-07 — Un interés que escanea un vuelo recién cerrado crashea

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** si un vuelo cierra entre el `Registry.select` y el `call` del escaneo, el `call` hace exit `{:noproc, _}`. El interés se reinicia, re-escanea y puede avisar dos veces.
- **Opciones consideradas:** let it crash; capturar el exit en el escaneo y saltear el vuelo.
- **Elegida:** let it crash.
- **Motivo:** "siempre suponemos que puede pasar, es preferible avisar dos veces que no avisar nunca."

## 2026-11-07 — obtener_datos sin reservas y JSON del vuelo con la oferta

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el estado del `Vuelo` ahora tiene el mapa `reservas`, que llegaría a los intereses y a los `vuelos_coincidentes` de cada usuario.
- **Opciones consideradas:** `obtener_datos/1` sin `reservas` y JSON con `vuelo_tiempo_oferta_minutos` y `vuelo_fin_oferta`; devolver todo y no cambiar el JSON; lo primero más la cantidad de reservas pendientes.
- **Elegida:** `obtener_datos/1` devuelve el estado sin `reservas`. El JSON suma `vuelo_tiempo_oferta_minutos` y `vuelo_fin_oferta`, y los `vuelo_asiento_*` muestran los disponibles.
- **Motivo:** pendiente.

## 2026-11-07 — Si el Usuario no puede encargar un mail pedido por cast, crashea

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `notificar_compra_confirmada` y `notificar_reserva_cancelada` son `cast` (se mantuvo `cast` para que el `Vuelo` no espere ni dependa de cada `Usuario`). Si `start_envio/1` devuelve `{:error, _}`, no hay a quién responderle.
- **Opciones consideradas:** let it crash; `Logger.error` y seguir; guardar el aviso sin loguear.
- **Elegida:** let it crash (`{:ok, _pid_envio} = EnvioMailSupervisor.start_envio(mail)`). El `Usuario` se reinicia y pierde su historial de avisos; el mail no sale.
- **Motivo:** pendiente.

## 2026-11-07 — El estado de Vuelo y Usuario sobrevive a su proceso en un Agent gemelo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al crashear, el supervisor relanza al `Vuelo` o al `Usuario` con sus argumentos originales: el `Vuelo` vuelve con todos los asientos, sin reservas y con la oferta desde cero (se pueden revender asientos); el `Usuario` vuelve sin vuelos coincidentes, compras ni cancelaciones. Por ahora se resuelve dentro de un solo nodo; la distribución viene después.
- **Opciones consideradas:** dónde guardar la copia: una tabla ETS por tipo con un dueño sin lógica; un único `GenServer` guardián por tipo; un guardián por proceso (`Agent` gemelo). Qué procesos recuperan estado: solo `Vuelo`; `Vuelo` y `Usuario`; también `InteresVuelo`.
- **Elegida:** un `Agent` gemelo por cada proceso, para `Vuelo` y `Usuario`. `InteresVuelo` no recupera estado (puede reenviar avisos tras un crash).
- **Motivo:** pendiente.

## 2026-11-07 — El Vuelo y el Usuario copian su estado completo al gemelo con cast

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** en cada cambio de estado (reserva, compra, aviso recibido) el proceso tiene que dejar la copia en su `Agent` gemelo.
- **Opciones consideradas:** `Agent.update` (sincrónico) antes de responder; `Agent.cast` (asincrónico) y responder sin esperar.
- **Elegida:** `Agent.cast`, mandando siempre el estado completo (no solo el cambio).
- **Motivo:** "si no pude guardar que vendí el asiento anterior en el respaldo, cuando venda otro el respaldo lo voy a actualizar con ambas cosas."

## 2026-11-07 — Los gemelos tienen supervisor propio, son temporary y los repone su proceso

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el gemelo no puede morir con su proceso, y también puede caerse; si vuelve, vuelve vacío.
- **Opciones consideradas:** supervisor propio con gemelos `:temporary` y el proceso los monitorea y repone; supervisor propio con gemelos `:transient` (vuelven vacíos hasta la próxima escritura); gemelo y proceso linkeados.
- **Elegida:** `DynamicSupervisor` propio para los gemelos, con `restart: :temporary`. El `Vuelo`/`Usuario` monitorea a su gemelo y, ante el `:DOWN`, crea uno nuevo con su estado actual.
- **Motivo:** pendiente.

## 2026-11-07 — Módulos y Registry propios para los gemelos

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** por la convención de API del cliente, el `Agent` gemelo necesita un módulo con su API y un nombre para encontrarlo por id.
- **Opciones consideradas:** módulos `VueloRespaldo` y `UsuarioRespaldo` con un Registry propio cada uno; los mismos módulos registrados en el Registry de su proceso con clave `{:respaldo, id}`.
- **Elegida:** `AlwaysThursday.VueloRespaldo` y `AlwaysThursday.Usuario.UsuarioRespaldo`, con `VueloRespaldoRegistry` y `UsuarioRespaldoRegistry`.
- **Motivo:** "es un quilombo pero me parece que es mejor separar."

## 2026-11-07 — Un vuelo restaurado vuelve a publicar

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el `Vuelo` publica en `handle_continue(:publicar)` cada vez que arranca, también al reiniciarse con su estado restaurado.
- **Opciones consideradas:** volver a publicar; publicar solo cuando el vuelo es nuevo.
- **Elegida:** vuelve a publicar (no cambia el código actual; los intereses deduplican por `vuelo_id`).
- **Motivo:** pendiente.

## 2026-11-07 — El Vuelo crea a su gemelo y lo termina al cerrar

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** alguien tiene que crear el gemelo (la primera vez, y de nuevo si no existe al reiniciarse) y terminarlo cuando el vuelo cierra.
- **Opciones consideradas:** creación: el `Vuelo` en su `init` (busca su gemelo; si existe carga el estado, si no lo crea) o `start_vuelo/1` antes de crear el vuelo. Cierre: el `Vuelo` lo detiene antes de terminar con `:normal`, o el gemelo monitorea al vuelo (tendría que ser un `GenServer`).
- **Elegida:** el `Vuelo` crea a su gemelo en el `init` y lo detiene antes de terminar con `:normal`. El `Usuario` crea el suyo igual; como nunca termina, no lo detiene.
- **Motivo:** "el vuelo es el encargado."

## 2026-11-07 — Cada Registry de respaldos va con su supervisor bajo un rest_for_one

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** hay que ubicar en el árbol `VueloRespaldoRegistry`, `VueloRespaldoSupervisor`, `UsuarioRespaldoRegistry` y `UsuarioRespaldoSupervisor`.
- **Opciones consideradas:** hijos directos de la raíz `:one_for_one`; un supervisor intermedio por tipo con Registry y supervisor en `:rest_for_one`.
- **Elegida:** `VueloRespaldoRootSupervisor` y `UsuarioRespaldoRootSupervisor`, cada uno con su Registry y su `DynamicSupervisor` en `:rest_for_one`.
- **Motivo:** "no nos puede quedar inconsistente todo."

## 2026-11-07 — Si el Vuelo o el Usuario no puede crear su gemelo, crashea

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** crear el gemelo (en el `init` o al reponerlo por un `:DOWN`) puede fallar, por ejemplo si el supervisor de respaldos se está reiniciando.
- **Opciones consideradas:** let it crash; seguir sin gemelo y reintentar con `Process.send_after`.
- **Elegida:** let it crash. Si falla al reponer, el estado vivo se pierde y el proceso vuelve como nuevo.
- **Motivo:** pendiente.

## 2026-11-07 — Si el Vuelo o el Usuario no puede crear su gemelo, espera y reintenta (reemplaza la anterior)

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con let it crash, al caerse `VueloRespaldoSupervisor` los vuelos reciben el `:DOWN` de su respaldo antes de que el supervisor vuelva, el `start_child` falla y el vuelo vuelve de cero (sin reservas, oferta reiniciada). En la prueba pasó siempre, no como caso raro.
- **Opciones consideradas:** let it crash (la anterior); seguir sin respaldo y reintentar con `Process.send_after`; esperar en el lugar reintentando hasta que el supervisor esté disponible.
- **Elegida:** el proceso espera y reintenta crear su gemelo; mientras tanto no atiende reservas ni compras.
- **Motivo:** "es un caso raro pero no podemos quedarnos sin los estados de vuelo, prefiero recuperar el estado que seguir vendiendo asientos."

## 2026-11-07 — Reintento del gemelo: cada 100 ms, sin límite, también en el init

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al esperar a que vuelva el Registry o el supervisor de respaldos hay que definir cada cuánto se reintenta, hasta cuándo, y si el `init` (que busca el respaldo en el Registry) también espera.
- **Opciones consideradas:** intervalo de 10 ms o de 100 ms; sin límite o con límite (después crashea); esperar también en el `init` (frena al supervisor de vuelos) o solo al reponer por `:DOWN`.
- **Elegida:** 100 ms entre intentos, sin límite, y también en el `init`. Se atrapa el `ArgumentError` de `Registry.lookup` y el exit de `start_child`.
- **Motivo:** pendiente.

## 2026-11-07 — Se asume el riesgo de que se caiga un Registry

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** en una prueba manual, matar cualquier Registry (`VueloRegistry`, `InteresVueloRegistry`, los de respaldos) con `Process.exit(pid, :kill)` tiró toda la aplicación. La causa exacta no se verificó. Un Registry no ejecuta código nuestro, las búsquedas corren en el proceso que llama y no muere cuando muere un proceso registrado; quedan como causas un bug de la librería o falta de memoria (que tira el nodo entero).
- **Opciones consideradas:** investigar la causa y darle más tolerancia al árbol; asumir el riesgo y cubrirlo con la tolerancia a fallos entre nodos de la etapa distribuida.
- **Elegida:** asumir el riesgo. Si pasa, se pierde la aplicación de ese nodo, igual que si se cayera el nodo.
- **Motivo:** "es un riesgo muy bajo."

## 2026-11-10 — Distribución de procesos con Horde

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** pasar de un nodo a varios. Hay que decidir en qué nodo vive cada `Vuelo`/`Usuario` y cómo se lo encuentra desde cualquier nodo.
- **Opciones consideradas:** Horde (`Horde.Registry` + `Horde.DynamicSupervisor`, AP, CRDTs); `:global` con ubicación propia (CP, locks en todo el cluster); partición por hash del id (anillo consistente, migración propia).
- **Elegida:** Horde.
- **Motivo:** pendiente.

## 2026-11-10 — Formación del cluster con libcluster (Gossip)

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** los nodos tienen que descubrirse y conectarse.
- **Opciones consideradas:** libcluster `Gossip` (multicast); libcluster `Epmd` con lista fija; `Node.connect` manual.
- **Elegida:** libcluster con estrategia `Gossip`. La configuración (puerto, dirección multicast) quedó sin confirmar; ver `docs/distribucion-en-curso.md`.
- **Motivo:** pendiente.

## 2026-11-10 — Requisito: estado consistente y sin sobreventa en todo el sistema

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al elegir Horde (AP) aparecen dos riesgos de sobreventa: respaldo atrasado si cae el nodo después de confirmar, y dos procesos del mismo vuelo durante una partición.
- **Opciones consideradas:** —
- **Elegida:** cualquier cambio de estado se valida y se replica antes de confirmarse. Vale para todo el sistema (`Vuelo`, `Usuario`), con la excepción de `InteresVuelo` (ver más abajo).
- **Motivo:** "Cualquier cambio de estado requiere una validacion para estar seguro de no generar sobreventa."

## 2026-11-10 — Replicación pasiva (primario + copias)

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** se discutió si cada nodo corre su propio `Vuelo` (replicación activa) o si hay un único `Vuelo` que decide y los demás nodos solo guardan copias.
- **Opciones consideradas:** pasiva (un `Vuelo` por id en el cluster, copias en Agents); activa (un `Vuelo` en cada nodo; requiere orden total de operaciones con líder o consenso tipo Raft/`:ra`, y deja sin sentido a Horde).
- **Elegida:** pasiva, siguiendo con Horde.
- **Motivo:** pendiente.

## 2026-11-10 — Replicación síncrona a todas las réplicas (reemplaza el cast al gemelo)

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** hoy el `Vuelo`/`Usuario` contesta y después manda el estado al gemelo con cast; si el nodo cae en el medio, una compra confirmada se pierde y el asiento se revende.
- **Opciones consideradas:** mantener cast; call antes de contestar; call solo para compras. Esperar a todas las réplicas o a la mayoría (con versiones).
- **Elegida:** `call` síncrono a **todas** las réplicas antes de contestar al cliente, mandando el estado completo.
- **Motivo:** pendiente. (Se preguntó "¿para qué esperar si el proceso ya tiene el último estado?" y se mantuvo la decisión al ver que, si el nodo cae antes de replicar, la compra confirmada se pierde y el asiento se revende.)

## 2026-11-10 — El mail de compra confirmada sale después de replicar (reabre "Mail de compra confirmada, disparado por el Vuelo")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** hoy `confirmar_compra` avisa al `Usuario` antes de guardar el respaldo.
- **Opciones consideradas:** después de que todas las réplicas confirmen; dejarlo antes.
- **Elegida:** el aviso (y por lo tanto el mail) sale cuando la compra está confirmada en todos los nodos. Sigue disparándolo el `Vuelo`.
- **Motivo:** pendiente.

## 2026-11-10 — Una copia del estado en cada nodo, un Agent por vuelo/usuario

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** factor de replicación y forma de guardar la copia en cada nodo.
- **Opciones consideradas:** una réplica en otro nodo; copia en todos los nodos; K réplicas. Un Agent por vuelo por nodo; un proceso de respaldo por nodo con un mapa; ETS por nodo.
- **Elegida:** copia en todos los nodos, un Agent por vuelo (y por usuario) en cada nodo (evolución de `VueloRespaldo`/`UsuarioRespaldo`).
- **Motivo:** pendiente.

## 2026-11-10 — Partición de red: UniformQuorumDistribution de Horde

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con la red partida, los dos lados podrían vender el mismo vuelo.
- **Opciones consideradas:** `UniformDistribution` y aceptar el riesgo; `UniformQuorumDistribution`; quórum propio antes de cada escritura.
- **Elegida:** `UniformQuorumDistribution`. **Atención:** está en conflicto con `members: :auto` (ver la decisión de membresía y `docs/distribucion-en-curso.md`).
- **Motivo:** pendiente.

## 2026-11-10 — Réplica que no contesta: no se la espera en esa escritura y sigue en el grupo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con "esperar a todas", un nodo caído o lento frenaría todas las escrituras.
- **Opciones consideradas:** sacarla y seguir; deshacer y rechazar; let it crash. Para ponerla al día: dejarla en el grupo (la próxima escritura con estado completo la actualiza); terminarla y que el nodo la recree; reintento en segundo plano.
- **Elegida:** si vence el timeout, en esa escritura no se la espera y se confirma con las que contestaron; sigue en el grupo `:pg` y la próxima escritura (estado completo + versión) la pone al día. El valor del timeout no está definido.
- **Motivo:** "asegurandonos que eventualmente la copia que estaba caida o lenta reciba el estado faltante."

## 2026-11-10 — Las réplicas de cada vuelo/usuario forman un grupo `:pg` con scope propio

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el `Vuelo` tiene que saber a qué Agents escribirles, y esa lista cambia (nodos nuevos, réplicas caídas).
- **Opciones consideradas:** grupo `:pg`; lista en el estado del `Vuelo` con monitores; preguntar a cada nodo en cada escritura. Scope propio o el por defecto. Con o sin `:pg.monitor`.
- **Elegida:** un grupo `:pg` por vuelo y por usuario, en un scope propio (nombre sin confirmar). El `Vuelo`/`Usuario` consulta `:pg.get_members` en cada escritura; no usa `:pg.monitor`.
- **Motivo:** pendiente.

## 2026-11-10 — Número de versión en el estado de Vuelo y Usuario

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** copias viejas que llegan tarde podrían pisar una venta; hay que detectar réplicas atrasadas.
- **Opciones consideradas:** campo `version`; sin versión, ordenando las copias a través del propio `Vuelo`.
- **Elegida:** `version` en el estado; cada cambio la incrementa y un Agent ignora estados con versión menor o igual a la suya.
- **Motivo:** pendiente.

## 2026-11-10 — Restauración: se pide el estado a todo el grupo y se toma la versión más alta

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** cuando Horde vuelve a levantar un `Vuelo` en otro nodo, la copia local podría estar atrasada.
- **Opciones consideradas:** leer la copia local; pedir a todos los miembros y quedarse con la versión más alta.
- **Elegida:** pedir a todos los miembros del grupo `:pg` y tomar la versión más alta. Qué pasa si un miembro no contesta (timeout) no está definido.
- **Motivo:** pendiente.

## 2026-11-10 — Un nodo que se suma pide las copias al arrancar

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** un nodo nuevo no tiene copias de lo que ya existe.
- **Opciones consideradas:** cada `Vuelo` reacciona a `:nodeup`; el nodo nuevo pide las copias; el nodo nuevo empieza sin copias. Cuándo: solo al arrancar; periódico; al arrancar y en `:nodeup`.
- **Elegida:** un proceso sincronizador de cada nodo, solo al arrancar, recorre los grupos (`:pg.which_groups`) y crea los Agents que faltan copiando la versión más alta.
- **Motivo:** "no es algo que deba encargarse el proceso" (el `Vuelo`).

## 2026-11-10 — Un Agent caído lo reinicia su supervisor y se copia solo del grupo (reabre "Los gemelos tienen supervisor propio, son temporary y los repone su proceso")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con el `Vuelo` fuera de la gestión de copias y el sincronizador solo al arrancar, nadie reponía un Agent caído en un nodo vivo.
- **Opciones consideradas:** aceptar el riesgo; el sincronizador monitorea; el `Vuelo` monitorea y repone; el supervisor reinicia y el Agent se copia del grupo en su `init`. Restart `:permanent` o `:transient`.
- **Elegida:** el supervisor lo reinicia; en su `init` el Agent se une al grupo y copia la versión más alta. Restart `:transient`.
- **Motivo:** pendiente.

## 2026-11-10 — Scope `:pg`, supervisor de Agents y sincronizador bajo un rest_for_one

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** si cae el scope, los Agents quedan fuera de los grupos; si cae el supervisor de Agents, el nodo pierde sus copias.
- **Opciones consideradas:** `:rest_for_one` (scope → supervisor de Agents → sincronizador); hijos sueltos `:one_for_one`.
- **Elegida:** `:rest_for_one` en ese orden; si cae algo, se reinicia lo que sigue y el sincronizador vuelve a copiar.
- **Motivo:** pendiente.

## 2026-11-10 — Se sacan los Registry de respaldos

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con `:pg`, `:pg.get_local_members` ya dice si el nodo tiene una copia.
- **Opciones consideradas:** sacar los `Registry` y usar solo `:pg`; mantenerlos además de `:pg`.
- **Elegida:** sacarlos.
- **Motivo:** son redundantes con `:pg`.

## 2026-11-10 — InteresVuelo: solo Horde, sin copias

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** excepción a la regla de consistencia. El estado de un interés son sus argumentos más `vuelos_notificados`.
- **Opciones consideradas:** mismo esquema que `Vuelo`; solo Horde (relanza con los argumentos originales); mover los intereses al estado del `Usuario`.
- **Elegida:** solo Horde, sin copias. Si se cae un nodo se pierde `vuelos_notificados`.
- **Motivo:** "si se manda un mail nuevamente no pasa nada".

## 2026-11-10 — Membresía de Horde: members :auto

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** cómo entran y salen los nodos del reparto de Horde.
- **Opciones consideradas:** `members: :auto`; lista fija.
- **Elegida:** `:auto`. **Conflicto abierto:** el `NodeListener` de Horde saca de la lista los nodos desconectados, así que en una partición cada lado tiene el 100 % de sus miembros vivos y `UniformQuorumDistribution` no apaga a ninguno. Hay que resolverlo (ver `docs/distribucion-en-curso.md`).
- **Motivo:** pendiente.

## 2026-11-10 — El puerto HTTP de cada nodo se calcula a partir de su nombre

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** varios nodos en la misma máquina necesitan puertos distintos.
- **Opciones consideradas:** variable de entorno `PORT`; calcularlo con el nombre del nodo.
- **Elegida:** calcularlo con el nombre del nodo. La regla exacta no está definida.
- **Motivo:** "esto no importa mucho".

## 2026-11-14 — Partición de red: la minoría la frena el propio Vuelo/Usuario con quórum propio (reabre "Partición de red: UniformQuorumDistribution de Horde" y "Réplica que no contesta")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** se verificó con 3 nodos reales que Horde 0.10.0 (última versión publicada) **no apaga** los procesos del lado en minoría: es un bug (`processes_for_node` nunca coincide con lo que devuelve la tabla), confirmado y corregido upstream en el commit `20195db` de `elixir-horde/horde`, pero sin versión publicada. Solo rechaza `start_child` nuevos con `{:error, :quorum_not_met}`. Con `members: :auto` además cada lado se ve con el 100 % de sus miembros. Aun arreglado, Horde actuaría recién al detectar la partición (45 a 75 s con `net_ticktime` por defecto).
- **Opciones consideradas:** nadie la frena (AP, `:auto`); la frena el propio `Vuelo`/`Usuario` con quórum propio; la frena Horde usando el commit de GitHub; las dos; consultarlo con los profes.
- **Elegida:** antes de confirmar una escritura, el `Vuelo`/`Usuario` verifica que contestaron réplicas de **más de la mitad de los miembros** del cluster; si no, rechaza la operación. Requiere membresía explícita (ver la decisión siguiente). Ajusta "réplica que no contesta": no se la espera, **siempre que quede mayoría**. Cómo se cuentan las respuestas (réplicas `:pg` contra miembros de Horde) queda por definir.
- **Motivo:** pendiente.

## 2026-11-14 — Membresía de Horde: lista fija en la config, más una función de baja (reabre "Membresía de Horde: members :auto")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el quórum propio necesita saber "más de la mitad de cuántos"; con `:auto` Horde saca de la lista a los nodos desconectados y cada lado de una partición se cree mayoría. Verificado con nodos reales: `Horde.Cluster.set_members` en un solo nodo se propaga a todos por el CRDT; un nodo que arranca con la config extendida (`[a, b, c, d]`) se suma sin reiniciar a los demás, y un nodo que arranca con una lista más corta no borra a nadie.
- **Opciones consideradas:** lista fija en la config; lista inicial más alta y baja manuales; `NodeListener` propio (alta automática, baja manual).
- **Elegida:** lista fija en la config (`members: [...]`). Para agregar un nodo se lo levanta con la config extendida. Para sacarlo, una función que llama a `Horde.Cluster.set_members` sin ese nodo (nombre y módulo a definir).
- **Motivo:** "por simplicidad".

## 2026-11-14 — Se mantiene UniformQuorumDistribution como estrategia de distribución de Horde

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con quórum propio frenando las ventas de la minoría, quedaba decidir si Horde sigue usando `UniformQuorumDistribution` (que en 0.10.0 no apaga a la minoría por un bug, pero sí le impide crear o relanzar procesos: `start_child` → `{:error, :quorum_not_met}`) o pasa a `UniformDistribution`.
- **Opciones consideradas:** `UniformQuorumDistribution` (la minoría no relanza los procesos de la mayoría; en la minoría no se pueden ni consultar esos vuelos); `UniformDistribution` (la minoría relanza todo, se puede consultar con estado posiblemente viejo, pero duplica todos los procesos de la mayoría).
- **Elegida:** `UniformQuorumDistribution`.
- **Motivo:** "prefiero perder disponibilidad y mantener lo mas posible la consistencia".

## 2026-11-14 — Quórum propio: cuentan las réplicas que confirmaron haber guardado la escritura

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** definir qué cuenta como voto en el quórum propio de `Vuelo`/`Usuario`. El denominador son los miembros de Horde (`Horde.Cluster.members`, la lista fija, incluidos los muertos); no puede ser el grupo `:pg` porque en una partición se achica.
- **Opciones consideradas:** réplicas que confirmaron haber guardado la escritura (incluida la copia local); nodos que Horde ve `:alive`.
- **Elegida:** la escritura se confirma si la guardaron réplicas de más de la mitad de los miembros, contando la copia local del nodo del `Vuelo`/`Usuario`.
- **Motivo:** pendiente.

## 2026-11-15 — Versión `{época, nodo, contador}` que no se reutiliza (reabre "Número de versión en el estado de Vuelo y Usuario")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con el quórum propio, una escritura rechazada puede quedar guardada en alguna réplica. Con "versión = contador" fallan dos casos: (1) sin partición, la siguiente escritura válida reutiliza el número y la réplica que guardó la rechazada la ignora; (2) en una partición `{a} | {b, c}`, el `Vuelo` relanzado en la mayoría numera desde la misma base que el de `a` (que Horde no apaga por el bug de 0.10.0) y quedan dos versiones iguales con distinto contenido.
- **Opciones consideradas:** no reutilizar el contador; versión `{época, contador}` sin reutilizar el contador; deshacer explícito (mandar el estado anterior con versión nueva). Para el empate de épocas (dos `Vuelo` relanzados a la vez): agregar el nodo a la versión; reservar la época con una mayoría antes de atender; confiar en que Horde mata al duplicado.
- **Elegida:** la versión es `{época, nodo, contador}` y se compara en ese orden. Al arrancar o relanzarse, el `Vuelo`/`Usuario` toma la época más alta vista en la restauración + 1, con su propio nodo. El contador sube en cada escritura, **aunque se rechace**. Un Agent ignora estados con versión menor o igual a la suya. Así las escrituras del dueño nuevo siempre le ganan a las del viejo (fencing) y, si dos dueños calculan la misma época, gana siempre el mismo según el nombre del nodo.
- **Motivo:** pendiente.

## 2026-11-15 — Escritura sin mayoría por timeout: se le contesta error al cliente

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** si vence el timeout de réplicas y no se junta mayoría, la escritura se rechaza, pero una réplica lenta pudo haberla guardado. Con la versión `{época, nodo, contador}` eso no corrompe nada: la próxima escritura válida la pisa.
- **Opciones consideradas:** contestar `{:error, ...}` como cualquier rechazo; un error específico de resultado incierto ("consultá tu reserva").
- **Elegida:** se contesta un error como cualquier rechazo; el `Vuelo`/`Usuario` no aplica el cambio a su estado.
- **Motivo:** pendiente.

## 2026-11-15 — Timeouts: 1 s la escritura, 5 s la restauración, 6 s el cliente

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el `Vuelo`/`Usuario` hace `call` a las réplicas en dos momentos: al escribir (espera confirmaciones para juntar mayoría) y al restaurarse tras un relanzamiento de Horde (pide el estado a todo el grupo para tomar la versión más alta). Mientras espera no atiende otros pedidos. El `call` del cliente al `Vuelo` tiene que durar más que esas esperas, o el cliente recibe una excepción aunque la operación se termine confirmando.
- **Opciones consideradas:** el mismo valor para las dos esperas, igual al default de `call` (5 s); el mismo valor más corto (1 s); valores distintos, corto para la escritura y largo para la restauración.
- **Elegida:** valores distintos: **1 s** para la escritura (ronda de `call` en paralelo a las réplicas), **5 s** para la restauración y **6 s** para el `call` del cliente al `Vuelo`/`Usuario`.
- **Motivo:** "la justificación está ahí, me parece que las contras no superan los pros" (la escritura ocurre en cada reserva y una réplica sana contesta en milisegundos; la restauración solo ocurre al caerse un nodo y conviene esperar más para encontrar la versión más alta).

## 2026-11-15 — El scope `:pg` de las copias se llama `AlwaysThursday.GruposDeCopias`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** los grupos `:pg` de copias (uno por vuelo/usuario) viven en un scope propio que arranca en el árbol de cada nodo; el nombre tiene que ser igual en todos los nodos.
- **Opciones consideradas:** `AlwaysThursday.Replicas`; `AlwaysThursday.GruposDeCopias`.
- **Elegida:** `AlwaysThursday.GruposDeCopias`.
- **Motivo:** pendiente.

## 2026-11-15 — Regla del puerto HTTP: número final del nombre del nodo + 4000 (completa "El puerto HTTP de cada nodo se calcula a partir de su nombre")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** faltaba la regla concreta para calcular el puerto a partir de `node()`.
- **Opciones consideradas:** número final del nombre + 4000; hash del nombre llevado a 4000–4999.
- **Elegida:** número final del nombre + 4000 (`nodo2@maquina` → 4002). Sin nombre (`nonode@nohost`) o sin número final → 4000.
- **Motivo:** pendiente.

## 2026-11-15 — libcluster Gossip con la configuración por defecto

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** configurar la estrategia Gossip de libcluster (multicast UDP en la red local).
- **Opciones consideradas:** defaults de libcluster; defaults más `secret`; defaults más `if_addr`/`multicast_if` en loopback.
- **Elegida:** defaults de libcluster.
- **Motivo:** "si no anda bien vemos después".

## 2026-11-15 — Replicación separada por entidad: cada una con su Agent copia y su lógica de quórum

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `Vuelo` y `Usuario` tienen que hacer lo mismo (escritura con quórum, versión `{época, nodo, contador}`, restauración, cierre en todos los nodos) y sus copias son iguales.
- **Opciones consideradas:** todo separado por entidad; un Agent copia genérico con la lógica separada por entidad; un Agent copia genérico más un módulo de replicación compartido.
- **Elegida:** todo separado por entidad: se adaptan `VueloRespaldo`/`UsuarioRespaldo` (con sus supervisores) y la lógica de quórum, versión y restauración vive dentro de `Vuelo` y dentro de `Usuario`. Contra asumido: esa lógica queda duplicada.
- **Motivo:** pendiente.

## 2026-11-15 — Las copias de un vuelo/usuario nuevo se crean solo al crearlo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** un vuelo/usuario recién creado no tiene grupo `:pg`, y el sincronizador solo actúa al arrancar un nodo.
- **Opciones consideradas:** solo al crear (el `init` arranca una copia en cada nodo conectado); en cada escritura, crear las copias que falten en los nodos conectados.
- **Elegida:** solo al crear: en su `init`, el `Vuelo`/`Usuario` arranca una copia en cada nodo conectado (`Node.list()` más el propio) con el estado inicial, y esa es la primera escritura con quórum. Contra asumido: un nodo que vuelve de una partición sin reiniciarse no recibe las copias de lo creado mientras no estaba.
- **Motivo:** pendiente.

## 2026-11-15 — Restauración con quórum: tienen que contestar copias de más de la mitad de los miembros (completa "Restauración: se pide el estado a todo el grupo")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** si en la restauración contestan pocas copias, el `Vuelo` puede restaurarse con un estado viejo y sobrevender; si no contesta ninguna, arrancaría de cero.
- **Opciones consideradas:** tomar lo que conteste; exigir copias de más de la mitad de los miembros.
- **Elegida:** si el grupo `:pg` está vacío, es nuevo y arranca de cero. Si tiene miembros, tienen que contestar (dentro de los 5 s) copias de más de la mitad de los miembros de Horde; si no, el `init` falla y Horde lo reintenta. **EN REVISIÓN:** el mismo día se verificó que Horde 0.10.0 no reintenta un `init` que falla al relanzar (el proceso se pierde); reemplazado por "Restauración sin mayoría: el `init` no falla" (2026-11-19). Como la escritura también exige mayoría, las dos mayorías comparten al menos un nodo y la restauración ve la última versión confirmada.
- **Motivo:** pendiente.

## 2026-11-15 — Un Horde.Registry y un Horde.DynamicSupervisor por entidad, con nombres nuevos

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** los tres `Registry` y los tres `DynamicSupervisor` locales (vuelos, usuarios, intereses) pasan a Horde.
- **Opciones consideradas:** uno por entidad con los nombres de hoy; uno por entidad con nombres nuevos que indiquen que es del cluster; uno único para todo con claves `{:vuelo, id}`, etc.
- **Elegida:** uno por entidad con nombres nuevos (seis CRDTs con su lista de `members`; la función de baja los toca a todos). Los nombres concretos se definen aparte.
- **Motivo:** pendiente.

## 2026-11-15 — Nombres de los módulos de Horde: prefijo `Horde`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** convención de nombres para los seis módulos de Horde (registry y supervisor de vuelos, usuarios e intereses).
- **Opciones consideradas:** sufijo `Distribuido`; sufijo `DelCluster`; prefijo `Horde`.
- **Elegida:** prefijo `Horde`: `HordeVueloRegistry`, `HordeVueloSupervisor`, `HordeUsuarioRegistry`, `HordeUsuarioSupervisor`, `HordeInteresVueloRegistry`, `HordeInteresVueloSupervisor`.
- **Motivo:** pendiente.

## 2026-11-15 — Árbol de copias por nodo: scope `:pg` arriba y un subárbol por entidad (completa "Árbol por nodo")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con la replicación separada por entidad hay dos supervisores de copias y dos sincronizadores (`VueloSincronizador`, `UsuarioSincronizador`). Se sacan `VueloRespaldoRegistry`/`UsuarioRespaldoRegistry` y sus `RootSupervisor`.
- **Opciones consideradas:** un solo árbol `:rest_for_one` en línea (scope → copias de vuelos → copias de usuarios → sincronizadores); scope arriba y un subárbol por entidad.
- **Elegida:** un supervisor `:rest_for_one` con [scope `AlwaysThursday.GruposDeCopias`, un supervisor `:one_for_one` con dos hijos]; cada hijo es un `:rest_for_one` de su entidad: [supervisor de copias, sincronizador]. Así la caída de lo de vuelos no arrastra a lo de usuarios, y la caída del scope reinicia todo.
- **Motivo:** pendiente.

## 2026-11-15 — Rebalanceo activo de Horde (`process_redistribution: :active`)

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al sumarse o volver un nodo, Horde puede dejarle solo los procesos nuevos o mover procesos existentes.
- **Opciones consideradas:** `:passive` (default, no mueve nada); `:active` (mata y relanza en el nodo nuevo los procesos que cambian de dueño).
- **Elegida:** `:active`. Cada vuelo/usuario movido pasa por una restauración con quórum.
- **Motivo:** "de última probamos cómo se comporta en los peores casos".

## 2026-11-15 — Presupuesto de reinicios más alto para los supervisores Horde de vuelos y usuarios

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con la restauración por quórum, un `init` que no junta mayoría falla y Horde lo reintenta; con el default (3 reinicios en 5 s) una ráfaga después de una caída o partición tira abajo el supervisor con todos los procesos del nodo.
- **Opciones consideradas:** defaults para todos; más alto solo para vuelos y usuarios; más alto para todos.
- **Elegida:** más alto para `HordeVueloSupervisor` y `HordeUsuarioSupervisor`; defaults en el resto. Valores concretos a confirmar.
- **Motivo:** pendiente.

## 2026-11-15 — Nombres del árbol de copias: se reusan los RootSupervisor existentes

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el árbol de copias por nodo tiene cuatro supervisores.
- **Opciones consideradas:** reusar `VueloRespaldoRootSupervisor`/`UsuarioRespaldoRootSupervisor` para las entidades y nombres nuevos arriba; todos nuevos (`VueloCopiasSupervisor`, …).
- **Elegida:** `CopiasRootSupervisor` (`:rest_for_one`: scope, `CopiasEntidadesSupervisor`), `CopiasEntidadesSupervisor` (`:one_for_one`: los dos de abajo), `VueloRespaldoRootSupervisor` y `UsuarioRespaldoRootSupervisor` (`:rest_for_one`: supervisor de respaldos, sincronizador).
- **Motivo:** pendiente.

## 2026-11-15 — Cierre del vuelo con lápida

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al cerrar hay que detener las copias de todos los nodos; un nodo ausente se queda con una copia huérfana que el sincronizador puede propagar y Horde puede revivir como vuelo.
- **Opciones consideradas:** detener lo que se pueda; lápida (escribir con quórum un estado `cerrado` antes de detener).
- **Elegida:** lápida. Antes de terminar, el `Vuelo` escribe con quórum (versión nueva) su estado marcado como cerrado y después detiene las copias. Una copia con estado cerrado termina sola, el sincronizador ignora los grupos cerrados y un `Vuelo` que se restaura y ve "cerrado" termina con `:normal`. Qué pasa si la lápida no junta mayoría: a definir.
- **Motivo:** pendiente.

## 2026-11-15 — Se saca el reintento cada 100 ms al crear respaldos (reabre la decisión del 2026-11-07)

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el reintento sin límite existía porque había un único respaldo local. Con copias en todos los nodos y quórum ya no es la única copia.
- **Opciones consideradas:** sacarlo; mantenerlo solo para la copia local con límite; mantenerlo sin límite.
- **Elegida:** sacarlo. Si crear o escribir una copia en un nodo falla, ese nodo no vota; si no queda mayoría, la operación falla como cualquier escritura sin quórum.
- **Motivo:** pendiente.

## 2026-11-15 — La función de baja de nodos va en la fachada

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la baja llama a `Horde.Cluster.set_members` sin el nodo en los seis módulos Horde.
- **Opciones consideradas:** en la fachada (`AlwaysThursday.dar_de_baja_nodo/1`); módulo propio `AlwaysThursday.Cluster`.
- **Elegida:** `AlwaysThursday.dar_de_baja_nodo(nodo)` en la fachada.
- **Motivo:** pendiente.

## 2026-11-15 — Rebalanceo `:active` en los tres supervisores Horde (completa "Rebalanceo activo de Horde")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `process_redistribution` se configura en cada `Horde.DynamicSupervisor`.
- **Opciones consideradas:** los tres (vuelos, usuarios, intereses); solo vuelos y usuarios.
- **Elegida:** los tres. Contra asumido: un interés movido se relanza con `vuelos_notificados` vacío y puede repetir mails.
- **Motivo:** pendiente.

## 2026-11-15 — Lápida sin mayoría: el Vuelo no cierra y reintenta

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al cerrar (fin de oferta o asientos agotados), la escritura de la lápida puede no juntar quórum.
- **Opciones consideradas:** el `Vuelo` no cierra y reintenta cada cierto tiempo, rechazando reservas y compras mientras tanto; el `Vuelo` crashea y Horde lo relanza.
- **Elegida:** el `Vuelo` queda "cerrando": rechaza reservas y compras y reintenta la lápida **cada 1 s** hasta juntar mayoría; recién ahí manda los avisos de cancelación, detiene las copias y termina.
- **Motivo:** pendiente.

## 2026-11-15 — Monitoreo de picos: un GenServer de monitoreo por nodo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la consigna pide algún tipo de monitoreo que permita identificar los picos de demanda.
- **Opciones consideradas:** un `GenServer` por nodo que acumula telemetría de requests y métricas de la VM, las loguea cada N segundos, las expone en `GET /monitoreo` y avisa si se supera un umbral; Phoenix LiveDashboard; solo logs de telemetría.
- **Elegida:** el `GenServer` `AlwaysThursday.Monitoreo.MonitorDeCarga`, uno por nodo. Métricas: requests por segundo, duración promedio de los requests, vuelos y usuarios vivos en el nodo, procesos totales y run queue. Reporta cada **5 s**. Pico = **umbral fijo de 50 requests por segundo**. `GET /monitoreo` muestra **todo el cluster**: el nodo que atiende le pide el resumen al monitor de cada nodo conectado.
- **Motivo:** pendiente.

## 2026-11-19 — Restauración sin mayoría: el `init` no falla, el proceso queda "restaurando" y reintenta (reabre "Restauración con quórum")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** se verificó (2026-11-15) que Horde 0.10.0 no reintenta un `init` que falla al relanzar: el `Vuelo`/`Usuario` se pierde para siempre. Pasa, por ejemplo, en una partición 2 contra 2 con 4 nodos (Horde relanza del lado que considera con quórum, pero ahí solo hay 2 copias y el quórum propio pide 3) o si se cae más de la mitad de los nodos.
- **Opciones consideradas:** (A) el `init` nunca falla: arranca "restaurando", restaura en `handle_continue`, reintenta con `Process.send_after` y contesta error mientras tanto; (B) el `init` se bloquea reintentando (bloquea al `HordeVueloSupervisor`/`HordeUsuarioSupervisor` de todo el nodo); (C) dejarlo como está (el vuelo y sus reservas se pierden).
- **Elegida:** (A). El `init` devuelve enseguida con `{:continue, ...}`; la restauración corre en `handle_continue` y, si no junta mayoría, se reintenta **cada 1 s** con `Process.send_after` hasta lograrlo. Mientras tanto el proceso no tiene estado y contesta a **todos** los pedidos (escrituras y consultas) el **mismo error que una escritura sin mayoría**. Contra asumido: si más de la mitad de los nodos murió para siempre, queda "restaurando" hasta que se use `dar_de_baja_nodo`.
- **Motivo:** pendiente.

## 2026-11-19 — InteresVuelo reintenta cada 1 s el aviso a un Usuario que no está disponible

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `InteresVuelo` hace `:ok = Usuario.notificar_vuelo_coincidente(...)`. Si el `Usuario` está "restaurando" (o la escritura no junta mayoría) contesta error, el match falla y el `InteresVuelo` crashea. Al reiniciarse arranca con `vuelos_notificados` vacío y su escaneo inicial reenvía el aviso (y repite los de todos los vuelos ya notificados). Si el `Usuario` sigue restaurando, cada reinicio vuelve a crashear: el bucle puede agotar los reinicios del supervisor Horde de intereses y tirar abajo todo el Horde de intereses del nodo. (Corregido el 2026-11-19: la primera versión decía que el aviso se perdía.)
- **Opciones consideradas:** dejarlo así (let it crash); reintentar más tarde con `Process.send_after`; ignorar el error sin marcar el vuelo como notificado.
- **Elegida:** el `InteresVuelo` reintenta el aviso **cada 1 s** hasta que el `Usuario` lo acepte; recién ahí marca el vuelo como notificado. Contra asumido: los avisos pendientes viven solo en el estado del `InteresVuelo` (sin copias) y se pierden si Horde lo relanza.
- **Motivo:** pendiente.

## 2026-11-19 — InteresVuelo: ante una salida del `call` al Usuario (timeout, `noproc`), let it crash

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el reintento cada 1 s cubre el caso en que el `Usuario` contesta error. Si el `call` no llega a contestar (timeout de 6 s, o `noproc` mientras Horde lo relanza), el que llama recibe un `exit`.
- **Opciones consideradas:** atrapar el `exit` con `try`/`catch :exit` y reintentar igual que con el error; dejar que el `InteresVuelo` crashee.
- **Elegida:** let it crash. El supervisor lo reinicia y el escaneo inicial reenvía el aviso. Contra asumido: se repiten los avisos de los vuelos ya notificados de esa ruta.
- **Motivo:** "No va a ser un caso tan común."

## 2026-11-19 — Escaneo del InteresVuelo: se saltean los vuelos que contestan error

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `handle_continue(:escanear)` llama a `Vuelo.obtener_datos` de cada vuelo de la ruta. Un `Vuelo` "restaurando" contesta error y `procesar` crashearía al leer `vuelo.vuelo_id`; mientras siga restaurando, todos los intereses de la ruta entrarían en bucle de reinicios.
- **Opciones consideradas:** let it crash; saltear los vuelos que contestan error; reintentar cada 1 s solo esos vuelos.
- **Elegida:** se filtran los vuelos que contestan error antes de `procesar`. Si `Vuelo.obtener_datos` **sale** (`noproc`, timeout), let it crash: el `InteresVuelo` se reinicia y vuelve a escanear. Contra asumido: ese interés no se entera de un vuelo salteado salvo que vuelva a escanear por otro reinicio.
- **Motivo:** "para qué quiero informar un vuelo que de todas maneras no está respondiendo. Si tiene algún problema me lo salteo y lo pierdo. No pasa nada."

## 2026-11-22 — Presupuesto de reinicios de `HordeVueloSupervisor` y `HordeUsuarioSupervisor`: sin límite (completa "Presupuesto de reinicios más alto")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** faltaba el valor concreto de `max_restarts`/`max_seconds`. En Horde 0.10.0, si se agota el presupuesto se cae todo el Horde de esa entidad en el nodo (el `ProcessesSupervisor` está envuelto en un `:one_for_all` con `max_restarts: 0`), con todos sus vuelos/usuarios y su CRDT. Solo consumen presupuesto los crashes de procesos ya corriendo (no los relanzamientos por caída de nodo o `:active`, ni la restauración o escritura sin mayoría).
- **Opciones consideradas:** moderado (~100 en 10 s, como `EnvioMailSupervisor`); proporcional a los procesos por nodo; prácticamente sin límite.
- **Elegida:** prácticamente sin límite, en los dos supervisores. Como `max_restarts` no acepta `:infinity`, se implementa con un número muy alto (valor exacto a confirmar al implementar). Contra asumido: un bucle de crashes no tiene freno; consume CPU y llena el log hasta que alguien lo note.
- **Motivo:** "preferimos dejar que empiece a consumir cpu y darnos cuenta de eso a matar vuelos sanos."

## 2026-11-22 — Escritura rechazada que resucita: se acepta y se documenta

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** una escritura que no junta mayoría se le contesta como error al cliente, pero puede haber quedado guardada en alguna copia (la local, o una lenta que guardó después del timeout). Si el `Vuelo`/`Usuario` muere antes de su próxima escritura, la restauración toma esa versión (la más alta) y el cambio rechazado aparece. No hay sobreventa (el cambio se validó contra los asientos) y la próxima escritura exitosa la pisa (el contador sube aunque se rechace), así que solo pasa si el proceso muere en ese intervalo.
- **Opciones consideradas:** (A) aceptarlo y documentarlo; (B) contestar un error distinto de "resultado incierto"; (C) compensar con otra ronda que escribe el estado sin el cambio; (D) escritura en dos fases (preparar/confirmar).
- **Elegida:** (A). El error por falta de mayoría significa "puede o no haberse aplicado". Contra asumido: el cliente puede recibir un error falso; si reintenta, recibe `:reserva_existente` o `:compra_existente`.
- **Motivo:** "no es tan catastrófico siempre y cuando Juan intente comprar de nuevo y le dé error que ya compró."

## 2026-11-22 — Horde de intereses dentro de `InteresVueloRootSupervisor` y con `process_redistribution: :passive` (reabre "Rebalanceo `:active` en los tres supervisores Horde")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** faltaba ubicar `HordeInteresVueloRegistry`/`HordeInteresVueloSupervisor`. Se verificó con 3 nodos reales (ver "Hallazgos 2026-11-22" en `distribucion-en-curso.md`): si se cae el PubSub de un nodo mueren todos sus suscriptores (están linkeados al registry del PubSub); reiniciar el Horde local no es un reinicio local sino el camino de apagado de Horde, y con `:active` a veces pierde procesos para siempre; con `:passive` se mudaron a los otros nodos sin perder ninguno; con el Horde en la raíz los intereses entran en bucle de reinicios mientras el PubSub no volvió y el Horde del nodo cae igual.
- **Opciones consideradas:** (A) dentro de `InteresVueloRootSupervisor` con `:active`; (B) dentro, con `:passive` solo para intereses; (C) en la raíz; (D) guardar la definición del interés en el estado replicado del `Usuario` y reconciliar los procesos; (E) `trap_exit` en `InteresVuelo` para sobrevivir a la caída del PubSub.
- **Elegida:** (B). `InteresVueloRootSupervisor` (`:rest_for_one`) queda [`AlwaysThursday.PubSub` → `HordeInteresVueloRegistry` → `HordeInteresVueloSupervisor`], reemplazando al `Registry` y al `DynamicSupervisor` locales. `HordeInteresVueloSupervisor` usa `process_redistribution: :passive`; vuelos y usuarios siguen con `:active`. Contra asumido: después de una caída del PubSub el nodo queda sin intereses (no se rebalancean) y la carga queda despareja hasta que se creen nuevos.
- **Motivo:** "con passive no se pierde ninguno"; "asumimos que se va a desbalancear un poco la carga pero no es tan jodido".

## 2026-11-22 — Orden de la raíz: libcluster primero y `MonitorDeCarga` después

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con la distribución se suman a la raíz `Cluster.Supervisor` (libcluster), `CopiasRootSupervisor`, los Horde de vuelos y usuarios y `MonitorDeCarga`. Restricciones que ya salían de lo decidido: cada `Horde...Registry` antes de su `Horde...Supervisor`; `CopiasRootSupervisor` antes de `HordeVueloSupervisor`/`HordeUsuarioSupervisor` (el `init` del `Vuelo` necesita el scope `:pg`, y al apagar los `Vuelo` terminan antes que sus copias); `MonitorDeCarga` antes del `Endpoint`; `Endpoint` último.
- **Opciones consideradas:** libcluster primero o después de copias y Horde; monitor al principio o justo antes del `Endpoint`.
- **Elegida:** `Cluster.Supervisor` primero (le da más chances al sincronizador de ver los grupos `:pg`, sin garantizarlo: ver el punto del sincronizador), `MonitorDeCarga` inmediatamente después (mide también la carga del arranque).
- **Motivo:** pendiente.

## 2026-11-22 — Presupuesto de `InteresVueloRootSupervisor`: el default

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** en el experimento del 2026-11-22, con el default (3 en 5 s), una caída del PubSub terminó tirando abajo el supervisor que contenía al PubSub y al Horde de intereses (Horde crashea durante su apagado y suma reinicios). En la app real eso escala a la raíz, que lo vuelve a levantar.
- **Opciones consideradas:** dejar el default; subirlo (por ejemplo 100 en 10 s).
- **Elegida:** el default. Contra asumido: una caída del PubSub probablemente gasta uno de los reinicios de la raíz.
- **Motivo:** "no es tan probable que pase este caso."

## 2026-11-22 — El sincronizador corre al arrancar y en cada `:nodeup` (reabre "Nodo nuevo: sincronizador solo al arrancar")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** con el sincronizador "solo al arrancar" quedaban dos agujeros: un nodo nuevo cuyo sincronizador corre antes de que Gossip lo conecte no ve grupos `:pg` y queda sin copias; y un nodo que estuvo aislado no recibe nunca las copias de los vuelos/usuarios creados durante la partición (una copia menos para su quórum).
- **Opciones consideradas:** (A) al arrancar y en cada `:nodeup`; (B) periódico cada N segundos; (C) al arrancar, esperando la conexión; (D) A + B.
- **Elegida:** (A). `VueloSincronizador` y `UsuarioSincronizador` quedan vivos, se suscriben con `:net_kernel.monitor_nodes(true)` y vuelven a recorrer los grupos en cada `{:nodeup, nodo}`. Contra asumido: cada conexión de un nodo dispara un recorrido de todos los grupos en todos los nodos. Pendiente: cómo se resuelve que `:pg` sincroniza sus grupos de forma asíncrona después del `:nodeup`.
- **Motivo:** pendiente.

## 2026-11-22 — Carrera entre `:nodeup` y `:pg`: el sincronizador recorre enseguida y otra vez un rato después

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el sincronizador recorre los grupos en cada `:nodeup`, pero `:pg` sincroniza la vista de grupos con el nodo recién conectado de forma asíncrona: si recorre demasiado pronto puede no ver los grupos y el nodo queda sin copias.
- **Opciones consideradas:** (A) esperar un tiempo fijo y recorrer; (B) recorrer enseguida y otra vez un rato después; (C) pedirle la lista de grupos al nodo que se conectó con `:erpc`; (D) no hacer nada.
- **Elegida:** (B). Segundo pase con `Process.send_after` (valor a confirmar). Contra asumido: sigue siendo una apuesta al tiempo y hace el doble de trabajo en cada conexión.
- **Motivo:** "para ir seguros, total esto va a correr con todos los nodos en la misma pc, dudo que tarde mucho."

## 2026-11-22 — Ronda de escritura a las copias con `Task.Supervisor.async_stream_nolink`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** en cada escritura el `Vuelo`/`Usuario` manda el estado completo a todas sus copias en paralelo, espera hasta 1 s y cuenta las que lo guardaron. Un `call` a una copia muerta o lenta lanza un `exit` en quien llama; si ese `exit` llega al `Vuelo`, se muere en medio de la escritura.
- **Opciones consideradas:** (A) `Task.async_stream` con `try`/`catch :exit` en cada tarea; (B) `Task.Supervisor.async_stream_nolink`; (C) `:erpc.multicall` por nodo; (D) `:gen_server.send_request`/`receive_response`.
- **Elegida:** (B). Las tareas no están linkeadas al `Vuelo`: una copia que falla o no contesta a tiempo vuelve como `{:exit, motivo}` y cuenta como "no guardó". Requiere un `Task.Supervisor` por nodo (nombre, ubicación y cantidad a definir). `VueloRespaldo.guardar_estado` deja de ser un `cast`.
- **Motivo:** pendiente.

## 2026-11-22 — `Task.Supervisor` de la ronda: uno por entidad, antes de cada Horde; segundo pase del sincronizador a los 5 s

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la ronda con `Task.Supervisor.async_stream_nolink` necesita un `Task.Supervisor` en cada nodo; y faltaba el valor del segundo pase del sincronizador después de un `:nodeup`.
- **Opciones consideradas:** uno compartido o uno por entidad; posición justo antes de cada Horde o junto a `CopiasRootSupervisor`; segundo pase a N segundos.
- **Elegida:** uno por entidad, cada uno en la raíz justo antes de su Horde (`HordeVueloSupervisor` / `HordeUsuarioSupervisor`). Nombres siguiendo la nomenclatura del proyecto (a confirmar). El sincronizador hace el segundo pase **5 s** después del `:nodeup`.
- **Motivo:** pendiente.

## 2026-11-22 — Restauración y sincronizador también leen las copias con `async_stream_nolink`; los `Task.Supervisor` van antes de `CopiasRootSupervisor`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** además de la escritura, la restauración del `Vuelo`/`Usuario` y el sincronizador leen las copias de otros nodos. Con un `call` común, una copia lenta o muerta lanza un `exit`: la restauración entraría en bucle de crashes (en vez de quedar "restaurando" y reintentar cada 1 s) y el sincronizador se reiniciaría en bucle.
- **Opciones consideradas:** mismo mecanismo en escritura, restauración y sincronizador; solo escritura y restauración; solo escritura.
- **Elegida:** el mismo mecanismo en los tres lugares. Como el sincronizador vive en `CopiasRootSupervisor`, los dos `Task.Supervisor` (`AlwaysThursday.VueloTareasSupervisor`, `AlwaysThursday.Usuario.UsuarioTareasSupervisor`) pasan a ir en la raíz **antes de `CopiasRootSupervisor`** (reemplaza "antes de cada Horde"). Restauración: espera hasta 5 s; escritura: hasta 1 s.
- **Motivo:** pendiente.

## 2026-11-22 — Dependencias de la distribución con versión exacta

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** hay que agregar `horde` y `libcluster`. El comportamiento de Horde 0.10.0 se verificó con nodos reales (incluido el bug del apagado de la minoría).
- **Opciones consideradas:** versión exacta; `~>` (acepta parches o menores).
- **Elegida:** versiones exactas: `{:horde, "0.10.0"}` (la verificada con nodos reales) y `{:libcluster, "3.4.1"}` (última 3.4.x; no se probó ninguna versión de libcluster, se eligió la de más rodaje frente a la 3.6.0 recién salida).
- **Motivo:** "para que no aparezcan cambios".

## 2026-11-22 — Un único error para escritura sin mayoría, "restaurando" y "cerrando"

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el `Vuelo`/`Usuario` contesta error cuando una escritura no junta mayoría, mientras está "restaurando" y (el `Vuelo`) mientras está "cerrando" sin mayoría para la lápida.
- **Opciones consideradas:** un solo error para las tres; uno para sin mayoría/restaurando y otro para cerrando.
- **Elegida:** un solo error, `{:error, :no_disponible}`, que la API devuelve como **503 Service Unavailable**. Contra asumido: el cliente no distingue un vuelo que está cerrando (no se va a resolver) de una indisponibilidad transitoria.
- **Motivo:** pendiente.

## 2026-11-22 — Fase del vuelo en el estado (lápida) y avisos pendientes del InteresVuelo

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la lápida necesita marcar el vuelo cerrado (y el "cerrando" cuando no junta mayoría); el reintento del aviso del `InteresVuelo` necesita guardar qué avisos faltan.
- **Opciones consideradas:** lápida con `cerrado: true` o con un campo de fase; avisos pendientes como mapa con los datos del vuelo o como `MapSet` de ids (volviendo a pedir los datos al `Vuelo`).
- **Elegida:** campo `estado_vuelo` con `:abierto | :cerrando | :cerrado` en el estado del `Vuelo`; `avisos_pendientes: %{vuelo_id => datos_del_vuelo}` en el estado del `InteresVuelo`.
- **Motivo:** pendiente.

## 2026-11-22 — La lista fija de miembros se escribe a mano en `config/dev.exs`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el quórum propio necesita una lista fija de miembros (decidido el 2026-11-14); faltaba dónde se escribe. Los nombres de nodo llevan el host de la máquina.
- **Opciones consideradas:** variable de entorno en `runtime.exs`; nombres fijos `nodo1..nodoN` con el host de `node()`; hardcodeada en `config/dev.exs`.
- **Elegida:** hardcodeada en `config/dev.exs`: `[:"nodo1@PC-masterRaceV2", :"nodo2@PC-masterRaceV2", :"nodo3@PC-masterRaceV2"]` (puertos 4001-4003). La lista se exige siempre: `config/test.exs` tiene la suya, `[:nonode@nohost]` (cluster de 1, sin caso especial en el código). Para sumar un nodo en runtime se agrega a la lista y se lo levanta; los demás no se reinician. Contra asumido: cada integrante la edita con su host y queda distinta en cada máquina.
- **Motivo:** "es lo más simple".

## 2026-11-22 — Las copias pasan de `Agent` a `GenServer` (reabre "Una copia del estado en cada nodo, un Agent por vuelo/usuario")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la copia tiene que guardar solo versiones mayores y contestar si guardó (voto del quórum), unirse al grupo `:pg` y copiar la versión más alta al arrancar, y terminar sola al recibir un estado cerrado (lápida). Un `Agent` no puede terminarse desde la función que ejecuta.
- **Opciones consideradas:** seguir con `Agent` (las copias cerradas las detiene el `Vuelo` o el sincronizador); pasar a `GenServer`.
- **Elegida:** `VueloRespaldo` y `UsuarioRespaldo` pasan a ser `GenServer` (uno por vuelo/usuario por nodo, igual que antes).
- **Motivo:** "para nosotros es lo mismo, si hay que escribir más código se escribe".

## 2026-11-22 — Nombres de los grupos `:pg`: `{:vuelo, vuelo_id}` y `{:usuario, usuario_id}`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** vuelos y usuarios comparten el scope `AlwaysThursday.GruposDeCopias`; cada sincronizador tiene que reconocer los grupos de su entidad en `:pg.which_groups`.
- **Opciones consideradas:** tupla con la entidad; solo el id.
- **Elegida:** `{:vuelo, vuelo_id}` y `{:usuario, usuario_id}`.
- **Motivo:** pendiente.

## 2026-11-22 — Crear un vuelo/usuario sin mayoría: el `init` devuelve `{:stop, ...}`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** la creación de las copias en el `init` es la primera escritura con quórum y puede no juntar mayoría.
- **Opciones consideradas:** el `init` devuelve `{:stop, :no_disponible}` (el cliente recibe 503); arrancar igual y quedar "restaurando".
- **Elegida:** el `init` devuelve `{:stop, :no_disponible}`; la creación falla con `{:error, :no_disponible}` (503). Las copias que se hayan creado quedan huérfanas.
- **Motivo:** "las copias huérfanas no molestan a nadie".

## 2026-11-22 — Usuario: primero la escritura con quórum, después el mail; los avisos por `cast` reintentan cada 1 s

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el `Usuario` mandaba el mail y después guardaba el aviso; ahora guardar es una escritura con quórum que puede fallar. `notificar_compra_confirmada` y `notificar_reserva_cancelada` son `cast`: no hay a quién contestarle un error.
- **Opciones consideradas:** (D1) escribir primero y mandar el mail solo con mayoría; dejar el orden actual. (D2) mandar el mail igual y perder el registro; reintentar la escritura cada 1 s; no mandar el mail.
- **Elegida:** en los tres avisos, primero se escribe con quórum y el mail sale solo si juntó mayoría. Los avisos por `cast` que no se pueden guardar (sin mayoría o "restaurando") quedan pendientes en el estado del `Usuario` y se reintentan **cada 1 s**; cuando se guardan, sale el mail. Contra asumido: los pendientes se pierden si el `Usuario` se reinicia.
- **Motivo:** pendiente.

## 2026-11-22 — Detalles de implementación de la replicación

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al bajar a código la replicación aparecieron detalles sin definir.
- **Opciones consideradas y elegidas:**
  - Valor de "sin límite" en `HordeVueloSupervisor`/`HordeUsuarioSupervisor` (1 000 000 o 10 000 en 1 s): **`max_restarts: 10_000`, `max_seconds: 1`**.
  - Estado del proceso `Vuelo`/`Usuario` (dos formas, o siempre la misma): **siempre `%{restaurando: bool, vuelo: mapa_o_nil, ...}`** (en el `Usuario`, `usuario:`); mientras restaura, `vuelo` es `nil`.
  - Motivo del cierre (campo del estado o mensaje de reintento): **campo `motivo_cierre` en el mapa del vuelo** (viaja en la lápida).
  - Copia que recibe la versión que ya tiene (cuenta o no como voto): **cuenta como guardado**.
  - Timeout del sincronizador para leer las copias (5 s o 1 s): **5 s**.
  - Detener las copias después de la lápida, aunque cada copia termina sola al recibir el estado cerrado (sacarlo o mantenerlo): **mantenerlo**, como un intento más.
  - Campo de los avisos por `cast` pendientes del `Usuario`: **`avisos_por_guardar`** (lista).
- **Motivo:** pendiente.

## 2026-11-22 — Se mantiene Gossip y el cluster corre en Docker (completa "libcluster Gossip con la configuración por defecto")

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** al levantar `nodo1..3` en la misma PC con Windows, Gossip falla con `{:error, :eaddrinuse}`: todos los nodos abren el mismo puerto UDP (45892) y en Windows `reuseaddr` no alcanza para compartirlo. Como `Cluster.Supervisor` es el primer hijo de la raíz, se cae la aplicación de esos nodos.
- **Opciones consideradas:** `Cluster.Strategy.Epmd` con la lista fija de miembros; `Cluster.Strategy.LocalEpmd`; mantener Gossip y correr cada nodo en un contenedor.
- **Elegida:** mantener Gossip y correr el cluster en Docker (un contenedor por nodo), que ya estaba previsto como opcional.
- **Motivo:** "igual íbamos a usar docker, así que armame directamente el docker para correrlo de ahí y nos ahorramos estos problemas de ejecución local".

## 2026-11-22 — Cómo corre la app en Docker

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** armar la imagen y la configuración para correr `nodo1..3` en contenedores.
- **Opciones consideradas:** `mix phx.server` en `dev` o `mix release` en `prod`; código copiado en la imagen o montado como volumen; cambiar la lista de miembros de `dev.exs` o un entorno `docker` nuevo; escuchar HTTP en `0.0.0.0` siempre o solo en Docker.
- **Elegida:** `mix phx.server` en `dev` (igual que local); código copiado en la imagen (cada cambio requiere `docker compose build`); la lista de `config/dev.exs` pasa a `nodo1@nodo1`, `nodo2@nodo2`, `nodo3@nodo3` (correr local fuera de Docker deja de formar cluster); el Endpoint escucha siempre en `0.0.0.0` en dev.
- **Motivo:** pendiente.
- **Agregado el mismo día:** cookie de Erlang fija en `docker-compose.yml` (`always_thursday_cookie`); puertos `4001`→`nodo1`, `4002`→`nodo2`, `4003`→`nodo3`; imagen base exacta `elixir:1.20.4-otp-29` (la misma versión que local).

## 2026-11-22 — La fachada reintenta la búsqueda en el registry hasta 500 ms antes de decir "no existe"

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `Horde.Registry` es eventualmente consistente: cada nodo sincroniza su copia con los demás cada 300 ms (`sync_interval` por defecto). Un vuelo recién creado en otro nodo todavía no aparece en el registry local: `POST /api/vuelos` respondía 500 (`CaseClauseError` con `{:error, :vuelo_inexistente}`) y una reserva inmediata desde otro nodo podía dar un 404 falso.
- **Opciones consideradas:** (A) la creación devuelve el pid y se consulta por pid; (B) el controlador arma la respuesta con los datos validados; (C) la fachada reintenta la búsqueda un rato antes de responder "no existe"; (D) bajar el `sync_interval` de los registries.
- **Elegida:** (C), con un máximo de **500 ms**, en `vuelo_existe?` y `usuario_existe?`. Contra asumido: un vuelo o usuario que de verdad no existe tarda ~500 ms en devolver 404.
- **Motivo:** "arregla todo con un solo cambio".

## 2026-11-23 — Monitoreo: el `MonitorDeCarga` se entera de cada request con un handler de `:telemetry`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** implementar el `MonitorDeCarga` decidido el 2026-11-15; necesita saber cuándo termina cada request y cuánto tardó.
- **Opciones consideradas:** handler de `:telemetry` sobre `[:phoenix, :endpoint, :stop]` (lo emite `Plug.Telemetry`, que ya estaba en el Endpoint); plug propio en el Endpoint. Para `:telemetry`: agregarla explícita en `mix.exs` o dejarla transitiva.
- **Elegida:** handler de `:telemetry`, con `{:telemetry, "~> 1.0"}` explícita en `mix.exs`.
- **Motivo:** pendiente.

## 2026-11-23 — Monitoreo: el handler avisa con `call` (5 s, let it crash) y el monitor lo engancha en su `init`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el handler corre en el proceso del request y tiene que pasarle el dato al monitor. Si el handler falla, `:telemetry` lo desengancha para siempre.
- **Opciones consideradas:** `cast`, `call` o contadores compartidos (`:counters`/ETS). Ante un `call` que falla: let it crash (se desengancha el handler) o capturar el exit en la API. Timeout: default (5 s) o corto. Quién engancha el handler: el `init` del monitor (desenganchando antes) o `Application.start`.
- **Elegida:** `call` por la API (`MonitorDeCarga.registrar_request/1`) con el timeout default de 5 s; let it crash; el `init` del monitor desengancha y vuelve a enganchar el handler. Contras asumidos: cada request espera al monitor antes de responder; si el `call` vence con el monitor vivo, el handler queda desenganchado hasta que el monitor se reinicie.
- **Motivo:** pendiente.

## 2026-11-23 — Monitoreo: métricas acumuladas desde que arrancó el monitor

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** definir la ventana de requests/s y de duración promedio, que son la base del pico (más de 50 requests/s).
- **Opciones consideradas:** últimos 5 s; acumulado desde el arranque; ventana deslizante.
- **Elegida:** acumulado desde el arranque. Contra asumido (visto en Docker el 2026-11-23): un pico corto casi no mueve el promedio, y una vez que el promedio supera el umbral el nodo sigue marcado en pico aunque la carga ya haya bajado, hasta que el promedio cae.
- **Motivo:** pendiente.

## 2026-11-23 — Monitoreo: vuelos y usuarios del nodo con `Horde.Registry.select` local

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** contar los vuelos y usuarios que corren en el nodo.
- **Opciones consideradas:** `Horde.Registry.select` filtrando por `node(pid) == node()` (lectura local); `Horde.DynamicSupervisor.which_children` (consulta a todo el cluster).
- **Elegida:** `Horde.Registry.select` sobre `HordeVueloRegistry` y `HordeUsuarioRegistry`. Contra asumido: el número puede estar un poco atrasado justo después de un relanzamiento.
- **Motivo:** pendiente.

## 2026-11-23 — Monitoreo: `Logger.info` cada 5 s y `Logger.warning` en el pico

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** qué hace el monitor con el resumen cada 5 s.
- **Opciones consideradas:** `Logger.info` siempre y `Logger.warning` en el pico; solo `warning` en el pico; además un historial de los últimos N resúmenes.
- **Elegida:** `Logger.info` con el resumen cada 5 s, o `Logger.warning` en su lugar si es pico. Sin historial.
- **Motivo:** pendiente.

## 2026-11-23 — Monitoreo: `GET /api/monitoreo` pregunta nodo por nodo a la lista fija de miembros

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el request llega a un nodo, que tiene que juntar el resumen del `MonitorDeCarga` de cada nodo.
- **Opciones consideradas:** función de API llamada nodo por nodo; en paralelo con `Task.Supervisor.async_stream_nolink`; `:erpc.multicall`. Nodos: conectados o lista fija. Nodo que no contesta: marcado, omitido o 503 para todo. Dónde se captura el error: en la API del monitor o en la fachada. Requests a `/monitoreo`: cuentan o se excluyen. Ruta: `/api/monitoreo` o `/monitoreo`. Formato: solo nodos o nodos + totales.
- **Elegida:** `MonitorDeCarga.obtener_resumen(nodo)` (devuelve `{:ok, resumen}` o `{:error, :no_disponible}`, con el `try … catch :exit` dentro de la API), llamada de a un nodo por `AlwaysThursday.obtener_monitoreo/0` sobre `:miembros_cluster`, timeout default de 5 s por nodo. Un nodo que no contesta aparece como `{"nodo": ..., "estado": "no_disponible"}` y la respuesta es 200. Los requests a `/monitoreo` cuentan como cualquier otro. Ruta `GET /api/monitoreo`, `AlwaysThursdayWeb.MonitoreoController` con `:obtener`. JSON: `{"nodos": [...]}`, sin totales.
- **Motivo:** pendiente.
- **Detalle de implementación (Claude):** `obtener_resumen` calcula el resumen en el momento de la consulta (mismo cálculo que el reporte cada 5 s), no devuelve el último reporte.

## 2026-11-23 — Antes de decidir "nuevo", el `init` de `Vuelo`/`Usuario` espera hasta 300 ms a que aparezcan copias en `:pg`

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el `init` decide "nuevo" o "relanzado" mirando solo la vista local de `:pg` (Horde relanza con los mismos argumentos de la creación, así que no se puede distinguir por ellos). Si Horde relanza o mueve el proceso a un nodo cuya vista de `:pg` todavía no tiene el grupo, arranca como nuevo: reservas vacías, asientos iniciales, oferta recalculada y versión `{1, nodo, 1}`. Si las copias viejas están en época 1 y el nombre del nodo nuevo es mayor, sus escrituras pisan las copias (sobreventa); si no, todas las escrituras dan 503 para siempre mientras `GET` muestra el estado inicial; si no ve mayoría, el `init` falla y el proceso se pierde. Lo mismo para `Usuario`.
- **Opciones consideradas:** (A) aceptar el riesgo y documentarlo; (B) preguntar "¿es nuevo?" con quórum a los miembros; (C) crear las copias antes del `Vuelo`, cuyo `init` siempre restaura; (D) esperar un poco antes de decidir "nuevo". Para D: una espera fija o reintentos cortos; solo `Vuelo` o los dos.
- **Elegida:** (D) en `Vuelo` y `Usuario`: si no ve copias, vuelve a mirar `:pg` **cada 50 ms hasta 300 ms**; si sigue sin verlas, se trata como nuevo (como antes). Contras asumidos: la ventana se achica pero no desaparece; cada creación espera los 300 ms enteros, y durante esa espera el supervisor Horde del nodo no crea ni relanza otros procesos.
- **Motivo:** "es un caso súper específico y poco probable".
- **Reconfirmada el mismo día** al ver el costo: como un proceso nuevo nunca tiene copias, **toda** creación espera los 300 ms; y como el `init` corre dentro del supervisor Horde del nodo (que atiende de a uno), cada nodo crea como máximo ~3 vuelos/s (y ~3 usuarios/s), con los relanzamientos haciendo fila detrás (`mix test` pasó de 0,2 s a ~10 s). Se consideró bajar el máximo, volver a A o pasar a B/C. Se mantiene. Motivo: "por consistencia".

## 2026-11-23 — No se actualizan las dependencias con vulnerabilidades conocidas

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** `mix deps.get` reporta CVE-2026-120287 en `plug` 1.20.3 (aplica: el Endpoint acepta multipart), CVE-2026-117678 en `idna` 7.1.0 (aplica: Swoosh codifica con `idna` el dominio del mail del usuario) y CVE-2026-128361/129344 en `phoenix` 1.8.16 (no aplican: Presence y sockets no se usan). Se arreglan con `plug` 1.20.4, `phoenix` 1.8.17 y `swoosh` 1.30.0 + `idna` 8.0.0.
- **Opciones consideradas:** actualizar todo; solo los parches (`plug`, `phoenix`); solo las que aplican (`plug`, `swoosh`/`idna`); no actualizar nada.
- **Elegida:** no actualizar nada.
- **Motivo:** "en ningún momento nos van a medir vulnerabilidades".

## 2026-11-23 — El front llega al cluster a través de un balanceador nginx

- **Decidido por:** tomas
- **Herramienta IA:** Claude
- **Contexto:** el proxy de Vite manda `/api` a `localhost:4000`, pero en Docker los nodos escuchan en `4001..4003`; en la demo de caída de un nodo, el front tiene que seguir llegando a un nodo vivo.
- **Opciones consideradas:** un nodo fijo; nodo configurable por variable de entorno; selector de nodo en la UI; balanceador nginx en Docker delante de los tres nodos.
- **Elegida:** servicio `balanceador` (`nginx:1.31.10-alpine`) en `docker-compose.yml`, puerto **4000** (el front no cambia), configuración en `nginx/nginx.conf`; los puertos 4001..4003 siguen abiertos. **Round-robin** (default). `proxy_connect_timeout` **10 s**; `max_fails`/`fail_timeout` por defecto (1 fallo → 10 s afuera). Resolución **dinámica** de `nodo1..3` (`resolve` + DNS de Docker `127.0.0.11`): nginx arranca aunque falte un nodo y reincorpora a un nodo que vuelve sin reiniciarse. Contra asumido: un `POST` que ya llegó a un nodo que se cuelga no se reenvía. El manejo del 503 en el front queda como estaba.
- **Motivo:** pendiente.
- **Detalle de implementación (Claude):** los nombres se vuelven a resolver cada **5 s** (`resolver ... valid=5s`); sin ese valor nginx usaría el TTL del DNS de Docker y tardaría mucho más en ver un nodo que vuelve.

## 2026-11-28 — Un aviso de oferta por usuario y vuelo

- **Decidido por:** integrante (nombre pendiente de confirmación)
- **Herramienta IA:** Codex
- **Contexto:** dos intereses del mismo usuario pueden coincidir con un vuelo. Un interés relanzado por Horde también puede volver a detectar un vuelo que ya avisó.
- **Opciones consideradas:** recordar los avisos por interés y vuelo, o por usuario y vuelo.
- **Elegida:** el `Usuario` se hace cargo de un único aviso de oferta por `vuelo_id` y conserva su estado en sus copias. El `:ok` al interés significa que el usuario ya registró el aviso con quórum y se hace cargo del envío. Cuando el usuario se restaura, revisa los pendientes. El resultado de la tarea permite registrar si el proveedor aceptó el envío.
- **Motivo:** «dos alertas superpuestas deberían de generar un solo aviso».

## 2026-11-28 — Reintentos de ofertas con Resend por SMTP

- **Decidido por:** integrante (nombre pendiente de confirmación)
- **Herramienta IA:** Codex
- **Contexto:** si el proveedor acepta un correo y la tarea cae antes de comunicarlo al usuario, al restaurar todavía se ve un aviso pendiente.
- **Opciones consideradas:** reintentar por SMTP sin clave, dejar el resultado incierto sin reenvío automático o usar un proveedor con clave de idempotencia. Para Resend se consideraron SMTP y HTTP.
- **Elegida:** usar Resend por SMTP. El primer intento y los reintentos del mismo aviso de oferta llevan el mismo contenido y la misma clave por usuario y vuelo en la cabecera `Resend-Idempotency-Key`. Resend conserva la clave durante 24 horas. [Idempotencia de Resend](https://resend.com/docs/dashboard/emails/idempotency-keys)
- **Motivo:** menor costo de implementación porque «el proyecto ya usa Swoosh con SMTP».

## 2026-11-28 — Reintentar el aviso pendiente mientras la oferta siga vigente

- **Decidido por:** integrante (nombre pendiente de confirmación)
- **Herramienta IA:** Codex
- **Contexto:** tras una caída, el usuario puede recuperar un aviso pendiente cuyo primer intento ocurrió hace más de 24 horas. El proveedor podría haber aceptado el correo sin que esa confirmación haya quedado guardada.
- **Opciones consideradas:** detener los reintentos al vencer el plazo de idempotencia o seguir intentando mientras la oferta siga vigente.
- **Elegida:** reintentar el aviso pendiente con la misma clave mientras la oferta siga vigente, incluso después de las 24 horas. Al terminar la oferta se dejan de iniciar reintentos. Un aviso cuya aceptación ya quedó registrada tampoco se reenvía.
- **Motivo:** «El usuario todavía puede enterarse a tiempo, pero podría recibir un segundo correo si Resend ya había aceptado el primero».

## 2026-11-28 — La tarea de correo coordina los reintentos de oferta

- **Decidido por:** integrante (nombre pendiente de confirmación)
- **Herramienta IA:** Codex
- **Contexto:** el usuario guarda la oferta pendiente con quórum. Una tarea puede obtener la aceptación de Resend durante una caída del usuario.
- **Opciones consideradas:** reintentar en la tarea supervisada o programar en el usuario tareas de un solo intento.
- **Elegida:** «los coordina la tarea». Una vez que conoce la aceptación, la tarea reintenta solo comunicar ese resultado hasta que el usuario lo guarde.
- **Motivo:** pendiente de confirmación.

## 2026-11-29 — Recuperar las ofertas pendientes aunque siga viva la tarea original

- **Decidido por:** integrante (nombre pendiente de confirmación)
- **Herramienta IA:** Codex
- **Contexto:** al restaurar el usuario, una tarea anterior puede seguir enviando la misma oferta o intentando confirmar que Resend la aceptó.
- **Opciones consideradas:** mantener un registro de tareas y consultar el aviso antes del envío, o relanzar los pendientes con su correo original y confiar en la clave del proveedor.
- **Elegida:** el usuario relanza las ofertas pendientes sin registrar tareas. La tarea comunica el resultado con `Usuario.finalizar_aviso_oferta/3`. La respuesta confirma la escritura con quórum. Una aceptación repetida puede confirmarse de nuevo. Si también llega un aviso de cierre, se conserva la aceptación.
- **Motivo:** «Ambas usan el mismo contenido y la misma clave de Resend por usuario y vuelo. Dentro de las 24 horas, Resend evita el segundo envío».
