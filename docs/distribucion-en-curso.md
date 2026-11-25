# Distribución: estado y traspaso

Documento de traspaso para retomar el trabajo, con cualquier persona o IA. Las decisiones están en
[`decisiones.md`](decisiones.md) (entradas del 2026-11-10 al 2026-11-23); acá está el resumen de lo
implementado, cómo correrlo y **lo que falta** (sección "Cómo seguir"). Las reglas de trabajo con IA siguen siendo las de [`AGENTS.md`](../AGENTS.md):
**cada punto abierto se consulta al humano, sin recomendar.**

**Estado al 2026-11-23:** **distribución y monitoreo implementados.** El cluster corre en Docker
(`docker compose up --build`, nodos `nodo1..3` en `localhost:4001..4003` y un balanceador nginx en `localhost:4000`) porque Gossip no funciona
con varios nodos en una misma PC con Windows. `mix test`: 16 de 16. Verificado con los 3 contenedores:
formación del cluster por Gossip, copias en los 3 nodos, caída del nodo del vuelo (Horde lo relanza y se
restaura con la reserva), vuelta del nodo (el sincronizador recrea las copias y `:active` le devuelve el
vuelo), rechazo con 503 sin mayoría y `GET /api/monitoreo` (conteos, pico y nodo caído marcado).

## Requisitos que guían el diseño

- Consigna: escalar en nodos, estado distribuido, si se cae un nodo se restaura desde los demás
  **sin perder reservas**, justificar CAP.
- Del equipo: **sin sobreventa**. Todo cambio de estado se valida y replica antes de confirmarse
  (todo el sistema salvo `InteresVuelo`).

## Diseño decidido

| Tema | Decisión |
|---|---|
| Modelo | Replicación **pasiva**: un único `Vuelo`/`Usuario` por id en el cluster decide; los demás nodos guardan copias. |
| Ubicación y registro | **Horde** (`Horde.Registry` + `Horde.DynamicSupervisor`). |
| Membresía de Horde | **Lista fija** en `config/dev.exs` (`:miembros_cluster`): `nodo1@nodo1`, `nodo2@nodo2`, `nodo3@nodo3` (nombres de los contenedores); en `config/test.exs`, `[:nonode@nohost]`. Se exige siempre. Alta: agregar el nodo a la lista y levantarlo (se propaga sin reiniciar a los demás, verificado). Baja: `AlwaysThursday.dar_de_baja_nodo/1` |
| Partición de red | **Quórum propio** en `Vuelo`/`Usuario`: una escritura se confirma solo si la **guardaron** réplicas (incluida la local) de más de la mitad de los miembros de Horde (lista fija, incluidos los muertos). |
| Distribución de Horde | Se mantiene **`UniformQuorumDistribution`**: la minoría no crea ni relanza procesos (aunque por el bug no apaga los que ya tiene). |
| Cluster | **libcluster 3.4.1** con **Gossip**, configuración por defecto, **en Docker** (`docker-compose.yml`, un contenedor por nodo). En una misma PC con Windows Gossip falla con `:eaddrinuse`, por eso no se corre el cluster fuera de Docker. |
| Copias | Una copia en **cada nodo**: un **`GenServer`** (`VueloRespaldo`/`UsuarioRespaldo`) por vuelo/usuario por nodo. Guarda solo versiones mayores y contesta `:guardado`/`:ignorado` (la misma versión cuenta como guardado). Al arrancar se pone al día con las otras copias sin bloquearse. La de vuelo termina sola al recibir la lápida. |
| Encontrar las copias | Un grupo **`:pg`** por vuelo/usuario (`{:vuelo, id}` / `{:usuario, id}`) en el scope **`AlwaysThursday.GruposDeCopias`**. El `Vuelo` consulta `:pg.get_members` en cada escritura. No hay `Registry` de respaldos. |
| Versión | `{época, nodo, contador}` en el estado de `Vuelo` y `Usuario`, comparada en ese orden. Al arrancar/relanzarse: época más alta vista en la restauración + 1, con el nodo propio. El contador sube en cada escritura **aunque se rechace**. Un Agent ignora estados con versión menor o igual (fencing del proceso viejo). |
| Escritura | Estado completo a **todas** las copias en paralelo con `Task.Supervisor.async_stream_nolink` (`VueloTareasSupervisor`/`Usuario.UsuarioTareasSupervisor`); se cuentan los **nodos distintos** que guardaron; recién después se contesta al cliente y se mandan los avisos/mails. |
| Réplica lenta/caída | Si vence el timeout, en esa escritura no se la espera **siempre que quede mayoría**; sigue en el grupo y la próxima escritura la pone al día. |
| Escritura sin mayoría (timeout) | `{:error, :no_disponible}` (la API responde **503**), el mismo error que "restaurando" y "cerrando". El cambio no se aplica, pero puede haber quedado en alguna copia y "resucitar" en una restauración (aceptado). |
| Timeouts | Escritura y creación de copias: **1 s**. Restauración, ponerse al día de una copia y sincronizador: **5 s**. `call` del cliente al `Vuelo`/`Usuario`: **6 s**. Reintentos (restauración, lápida, avisos): **cada 1 s**. Búsqueda en el registry en la fachada: hasta **500 ms** (cada 50 ms). |
| Estructura | Todo **separado por entidad**: `VueloRespaldo`/`UsuarioRespaldo` adaptados; la lógica de quórum/versión/restauración vive dentro de `Vuelo` y de `Usuario` (duplicada a propósito). |
| Creación de copias | **Solo al crear**: el `init` arranca una copia en cada nodo conectado (`Node.list()` + el propio) y esa es la primera escritura con quórum. Sin mayoría: el `init` devuelve `{:stop, :no_disponible}` (503) y las copias creadas quedan huérfanas. |
| Horde | Uno por entidad, prefijo `Horde`: `HordeVueloRegistry`, `HordeVueloSupervisor`, `HordeUsuarioRegistry`, `HordeUsuarioSupervisor`, `HordeInteresVueloRegistry`, `HordeInteresVueloSupervisor`. `process_redistribution: :active` en vuelos y usuarios, **`:passive` en intereses** (2026-11-22). Presupuesto de reinicios de vuelos y usuarios **prácticamente sin límite** (número muy alto; no se cae el Horde del nodo por un vuelo roto). |
| Cierre del vuelo | **Lápida**: escribe con quórum el estado marcado como cerrado, después detiene las copias. Sin mayoría: queda "cerrando", rechaza pedidos y reintenta **cada 1 s**. Copias, sincronizador y restauración ignoran/terminan ante un estado cerrado. |
| Baja de nodos | `AlwaysThursday.dar_de_baja_nodo(nodo)` en la fachada: `Horde.Cluster.set_members` sin el nodo en los seis módulos Horde. |
| Monitoreo | `AlwaysThursday.Monitoreo.MonitorDeCarga`, uno por nodo: requests/s, duración promedio, vuelos y usuarios del nodo, procesos y run queue; reporta cada **5 s**; pico = más de **50 requests/s**; `GET /api/monitoreo` junta los resúmenes de la lista fija de miembros, nodo por nodo (2026-11-23: handler de `:telemetry` con `call`, métricas acumuladas desde el arranque, ver `decisiones.md`). |
| Restauración | Un `Vuelo` relanzado por Horde pide el estado a **todos** los miembros del grupo y toma la versión más alta. Grupo vacío = nuevo. Tienen que contestar copias de **más de la mitad** de los miembros (quórums que se intersecan). Si no se junta: el `init` **no falla**, el proceso queda "restaurando" (restaura en `handle_continue`), reintenta **cada 1 s** y contesta a todo el mismo error que una escritura sin mayoría. |
| Aviso de interés a un `Usuario` no disponible | Si el `Usuario` contesta error, el `InteresVuelo` reintenta **cada 1 s** hasta que lo acepte; recién ahí marca el vuelo como notificado. Si el `call` sale (timeout, `noproc`): let it crash, y el escaneo al reiniciar reenvía el aviso. En el escaneo se saltean los vuelos que contestan error. |
| Nodo nuevo | Un **sincronizador** por nodo, **al arrancar y en cada `:nodeup`** (2026-11-22), recorre `:pg.which_groups` y crea los Agents faltantes copiando la versión más alta. El `Vuelo` no participa. |
| Agent caído en nodo vivo | (Ahora "copia caída".) La reinicia su supervisor (`:transient`) con los argumentos originales y se pone al día con las otras copias. |
| Árbol por nodo | `CopiasRootSupervisor` (`:rest_for_one`): scope `AlwaysThursday.GruposDeCopias` → `CopiasEntidadesSupervisor` (`:one_for_one`) → `VueloRespaldoRootSupervisor` y `UsuarioRespaldoRootSupervisor` (cada uno `:rest_for_one`: supervisor de respaldos → `VueloSincronizador`/`UsuarioSincronizador`). |
| `InteresVuelo` | **Solo Horde, sin copias.** Sus Horde van dentro de `InteresVueloRootSupervisor` (`:rest_for_one`: PubSub → `HordeInteresVueloRegistry` → `HordeInteresVueloSupervisor`). Si cae un nodo, Horde lo relanza con sus argumentos; se pierde `vuelos_notificados` (un mail repetido es aceptable). |
| Puerto HTTP | Número final del nombre del nodo + 4000 (`nodo2@...` → 4002); sin nombre o sin número → 4000. El Endpoint escucha en `0.0.0.0` en dev (para Docker). |

## Cómo correrlo y verificarlo

```sh
docker compose up -d --build   # nodo1..3 (localhost:4001, 4002, 4003) + balanceador (localhost:4000) + front (localhost:5173)
docker compose kill nodo3      # simula la caída de un nodo
docker compose start nodo3     # lo vuelve a levantar
docker compose down
mix test                       # local, sin Docker: cluster de 1 nodo (nonode@nohost)
```

Hace falta el `.env` (ver `.env.example`): `docker-compose.yml` lo pasa con `env_file`. **Ojo:** con el
`.env` real los mails salen de verdad (compra confirmada, reserva cancelada al vencer la oferta). Para
probar sin mandar mails, usar un `vuelo_tiempo_oferta_minutos` largo y no comprar, o apuntar
`SMTP_RELAY` a un servidor inexistente.

Para mirar el estado del cluster desde adentro (nodos conectados, grupos `:pg`, copias locales, en qué
nodo corre un vuelo), conectarse con un nodo oculto (`--hidden`, para no alterar la malla de nodos):

```sh
docker compose exec nodo1 elixir --sname ctl --hidden --cookie always_thursday_cookie -e '
  for n <- [:nodo1@nodo1, :nodo2@nodo2, :nodo3@nodo3] do
    Node.connect(n)
    grupos = :rpc.call(n, :pg, :which_groups, [AlwaysThursday.GruposDeCopias])
    IO.inspect({n, :rpc.call(n, Node, :list, []), grupos})
  end'
```

Pruebas hechas el 2026-11-22 con los 3 contenedores (todas bien): cluster formado por Gossip; copias de
cada vuelo/usuario en los 3 nodos; `kill` del nodo del vuelo → Horde lo relanza, se restaura con la
reserva (reservar de nuevo da 409); vuelta del nodo → el sincronizador le recrea las copias y `:active`
le devuelve el vuelo; con 1 de 3 nodos, crear usuario/vuelo da 503; 20 creaciones con reserva inmediata
desde otro nodo, todas 201.

## Cómo seguir (lo que falta)

Todo se consulta al humano con el formato de `AGENTS.md`, sin recomendar.

0. **Procesos que pasaron por una partición se pierden en la caída siguiente: causa investigada y
   aceptada como limitación conocida (2026-11-24).** Ver "Hallazgos de las pruebas en Docker
   (2026-11-24)" y la entrada del mismo día en `decisiones.md`. Queda para la entrega: explicarlo en la
   justificación de CAP.

1. **Monitoreo: implementado el 2026-11-23** (`MonitorDeCarga`, `GET /api/monitoreo`). Queda solo
   completar los motivos de sus decisiones (entradas del 2026-11-23 en `decisiones.md`).
2. **Riesgo "grupo vacío = nuevo": mitigado el 2026-11-23 (opción D).** Antes de decidir "nuevo", el
   `init` de `Vuelo`/`Usuario` vuelve a mirar `:pg` cada 50 ms hasta 300 ms. La ventana se achica pero no
   desaparece; consecuencias si igual pasa (sobreventa, vuelo trabado en 503 o perdido) y alternativas
   descartadas en `decisiones.md`. Cada creación tarda ~300 ms más y cada nodo crea como máximo ~3 vuelos/s y ~3 usuarios/s (`mix test` pasó
   de 0,2 s a ~10 s); reconfirmado sabiendo ese costo.
3. **Motivos pendientes — se dejan para el final del TP (2026-11-23).** (Hay que defenderlos en la entrega, sobre todo los de CAP). Buscar
   `Motivo:** pendiente` en `decisiones.md`. Incluye casi todas las del 2026-11-10 y 2026-11-15, las del
   2026-11-19 (`init` "restaurando", reintento cada 1 s, mismo error, reintento del aviso del
   `InteresVuelo`) y varias del 2026-11-22 (orden de la raíz, sincronizador en `:nodeup`, ronda con
   `async_stream_nolink`, `Task.Supervisor` por entidad, copias como `GenServer`, nombres de grupos
   `:pg`, error único, fase del vuelo, avisos del `Usuario`, detalles de implementación, Docker). Del
   2026-11-14: preguntar si para el quórum propio vale la frase "prefiero perder disponibilidad y
   mantener lo más posible la consistencia".
4. **Vulnerabilidades conocidas: decidido no actualizar (2026-11-23).** Dos aplican (`plug` multipart,
   `idna` en el dominio del mail) y dos no (`phoenix` Presence/sockets); detalle en `decisiones.md`.
5. **Dudas para los profes** (sección de abajo) y **otros pendientes del TP** (documentación de
   arquitectura con diagrama, clientes de prueba).
6. **Front: resuelto el 2026-11-23** con un balanceador nginx (`balanceador` en `docker-compose.yml`,
   `nginx/nginx.conf`) en el puerto 4000, round-robin y resolución dinámica de los nodos; el front no
   cambió. El 503 se sigue mostrando como cualquier otro error (decidido dejarlo así).

### Detalles de la implementación que conviene saber

- El `Vuelo`/`Usuario` pide la lista de miembros al **registry** (`HordeVueloRegistry`), no al
  supervisor: el `init` de un hijo de Horde corre dentro del proceso del supervisor y preguntarle desde
  ahí lo bloquearía. Las dos listas son iguales.
- `Usuario.obtener_vuelos_coincidentes/1` y `obtener_intereses_vuelos/1` devuelven la lista o
  `{:error, :no_disponible}`; `Vuelo.obtener_datos/1` devuelve `{:ok, datos}` o `{:error, :no_disponible}`.
- Si el `start_envio` del mail falla después de guardar un vuelo coincidente, el `Usuario` contesta
  `{:error, motivo}` y el `InteresVuelo` reintenta: el aviso puede quedar repetido en `vuelos_coincidentes`.
- Al arrancar un nodo, Horde puede relanzarle vuelos antes de que esté el PubSub (está más abajo en la
  raíz): el `handle_continue(:publicar)` fallaría, el `Vuelo` se reinicia y vuelve a restaurarse. No se
  vio en las pruebas.

## Hallazgos verificados en Horde 0.10.0 (2026-11-14)

Probado con 3 y 4 nodos reales en una máquina (código temporal, ya borrado):

- `Horde.Cluster.set_members` en **un solo nodo** se propaga a todos por el CRDT (alta y baja).
- Un nodo que arranca con la config extendida (`members: [a, b, c, d]`) se suma a la lista de todos
  **sin reiniciarlos** y empieza a recibir procesos nuevos. Un nodo que arranca con una lista más
  corta no borra a nadie y aprende los miembros que le faltan.
- La membresía vive solo en el CRDT en memoria: si Horde se reinicia en un nodo, arranca con lo que
  diga su config y completa el resto al reconectarse.
- **Bug:** al perder el quórum, `UniformQuorumDistribution` **no apaga** los procesos de la minoría
  (`processes_for_node` espera `{id, {nodo, _, _}}` pero la tabla devuelve `{nodo, _, _}`). Corregido
  upstream en el commit `20195db` de `elixir-horde/horde` (2026-10-03), sin versión publicada. Con
  ese arreglo aplicado a mano, en una corrida el apagado tiró abajo todo el árbol de Horde del nodo
  (observación propia, no confirmada). Lo que sí funciona: en la minoría, `start_child` devuelve
  `{:error, :quorum_not_met}`.
- Con `members: :auto`, durante una partición ambos lados corren el mismo proceso y siguen
  duplicados después de curarla (el `DynamicSupervisor` no los resuelve).

## Hallazgos verificados en Horde 0.10.0 (2026-11-15): relanzamientos y `init` que falla

Probado con 3 nodos reales (`a`, `b`, `c`), 30 procesos, `max_restarts: 1` (código temporal, ya borrado),
y confirmado leyendo `dynamic_supervisor_impl.ex` (`handoff_processes`, `update_process`, `add_children`):

- Cuando cae un nodo, o cuando `:active` mueve procesos a un nodo que vuelve, Horde los arranca con
  `start_child` en el nodo destino. **No cuentan como reinicios**: 6 procesos relanzados con
  `max_restarts: 1` no tiraron abajo el supervisor.
- Si ese `init` **falla**, el proceso **se pierde para siempre**: Horde ya borró su entrada del CRDT (o la
  dejó sin dueño, en el rebalanceo), no lo reintenta, y no vuelve aunque después el `init` funcione
  (30 → 24 en los dos casos).
- Solo un crash del proceso ya corriendo, reiniciado en el mismo nodo, consume `max_restarts`.
- `Horde.DynamicSupervisor` envuelve a su `ProcessesSupervisor` en un `:one_for_all` con
  `max_restarts: 0`: si los hijos agotan el presupuesto, cae todo el Horde del nodo (CRDT incluido).

## Hallazgo leyendo el código de Horde 0.10.0 (2026-11-19, no verificado con nodos reales)

- `UniformDistribution` elige el nodo con un hash ring (`libring`) sobre los miembros `:alive`, usando
  `:erlang.phash2` del child spec sin el `:id`. No mira la carga; con los mismos miembros, el mismo proceso
  va siempre al mismo nodo.
- `UniformQuorumDistribution.has_quorum?`: con una cantidad **par** de miembros descarta del conteo al
  primero en orden alfabético (desempate). Con 4 nodos partidos 2 contra 2, Horde da quórum al lado sin
  ese nodo y relanza ahí, pero el quórum propio (3 de 4) no se junta en ninguno de los dos lados.

## Hallazgos verificados en Horde 0.10.0 (2026-11-22): caída del PubSub y reinicio del Horde local

Probado con 3 nodos reales (`a`, `b`, `c`), 30 procesos suscriptos a un `Phoenix.PubSub` 2.4.1, matando el
PubSub de `c` (código temporal, ya borrado):

- **Un suscriptor de `Phoenix.PubSub` queda con `link` al registry del PubSub**: si el PubSub muere, mueren
  todos sus suscriptores del nodo (motivo `:killed`). Nunca quedan "vivos sin suscripción".
- **Reiniciar el `Horde.DynamicSupervisor` de un nodo vivo no es un reinicio local**: Horde entra en su
  camino de apagado (`:horde_shutting_down`), marca al miembro `:shutting_down` y suelta sus procesos en el CRDT.
  - Con `process_redistribution: :active`: casi siempre los procesos vuelven a arrancar en el mismo nodo (sin
    estado, re-suscriptos), pero a veces el miembro que se está apagando intenta arrancarlos en su
    `ProcessesSupervisor`, que ya no existe, y **se pierden para siempre** (2 de 7, en 2 de 3 tandas de 6 a 10
    reinicios). Una vez un proceso quedó vivo pero sin nombre en el `Horde.Registry` hasta el reinicio siguiente.
  - Con `:passive`: los procesos del nodo se mudaron a los otros nodos; no se perdió ninguno en lo probado.
- **Con el Horde en un supervisor `:one_for_one` aparte del PubSub**: los suscriptores mueren juntos y su
  `init` (que se suscribe) falla mientras el PubSub no volvió, así que se reinician en bucle; aun con
  `max_restarts: 1000` en el Horde, se agotó el presupuesto y cayó el Horde del nodo (inferido de los logs).
- En las dos ubicaciones, con el presupuesto por defecto (3 en 5 s) en el supervisor que los contiene, la
  cascada terminó tirando abajo ese supervisor entero en `c` (en la app real sería la raíz). Con 100 de
  presupuesto en ese supervisor, en la ubicación `:rest_for_one` sobrevivió (una corrida).

## Hallazgos de la implementación (2026-11-22)

- **`Horde.Registry` es eventualmente consistente entre nodos.** Recién creado un vuelo en otro nodo,
  el registry local puede todavía no tenerlo: `POST /api/vuelos` respondió 500 (`CaseClauseError` con
  `{:error, :vuelo_inexistente}` en `VueloController.crear/2`) porque, después de crear, la fachada lo
  busca y no lo encuentra. Lo mismo puede dar un 404 falso al reservar justo después de crear.
  **Resuelto el 2026-11-22:** la fachada reintenta la búsqueda hasta 500 ms (verificado en Docker: 20
  creaciones y 20 reservas inmediatas desde otro nodo, todas 201; un vuelo inexistente da 404 en ~590 ms).
- **El `init` de un hijo de Horde corre dentro del proceso del supervisor Horde.** Por eso el `Vuelo`
  y el `Usuario` le piden la lista de miembros al registry (`HordeVueloRegistry`) y no al supervisor:
  pedírsela al supervisor desde el `init` lo bloquearía.
- **Riesgo "grupo vacío = nuevo":** si un `Vuelo` se relanza en un nodo cuya vista de `:pg` todavía
  no tiene el grupo (por ejemplo, recién conectado), se crearía como vuelo nuevo con los asientos
  iniciales. No se vio en las pruebas. **Sin consultar.**
- **Gossip no funciona con varios nodos en una misma PC con Windows** (`:eaddrinuse` en el puerto UDP
  45892): se resolvió corriendo los nodos en Docker.

## Hallazgos de las pruebas en Docker (2026-11-24)

Se corrieron todas las pruebas de la sección "Pruebas de distribución" del `README.md`, incluida por
primera vez una **partición de red** (`docker network disconnect` de nodo1). Lo nuevo:

- **Vuelos que pasaron por una partición se pierden en la caída siguiente (grave, sin consultar).**
  Secuencia: vuelos `v1` y `v2` corriendo en nodo1 → se aísla nodo1 → la mayoría los relanza y
  restaura bien → se cura la partición (queda un solo proceso por vuelo, en nodo1, con el estado de la
  mayoría) → nodo1 se vuelve a caer (otra partición o `docker compose kill nodo1`) → `v1` y `v2` dan
  **404** en la mayoría y siguen en 404 después de que nodo1 vuelve. Las copias con las reservas
  siguen en nodo2 y nodo3, pero ningún proceso las usa.
  - Con la inspección: antes del `kill` los tres nodos veían 2 hijos en `HordeVueloSupervisor`;
    después del `kill`, nodo2 y nodo3 tienen **0 hijos** (nada que relanzar) y `HordeVueloRegistry`
    sigue apuntando a los pids muertos de nodo1. Durante la segunda partición se vio además que el CRDT
    del supervisor divergía: nodo1 creía tener 2 hijos y nodo2/nodo3, 0.
  - Control: un vuelo creado **después** de la partición, en nodo1, con `kill nodo1` se relanzó al
    instante. El usuario creado después de la partición también se relanzó en la segunda partición.
  - **Causa (investigada el 2026-11-24 con fotos del CRDT del supervisor, del `ProcessesSupervisor` de
    cada nodo y del registry, y leyendo el código de Horde 0.10.0):**
    1. **La minoría relanza procesos por una carrera.** Al aislarse, nodo1 detectó la caída de nodo2
       1 ms antes que la de nodo3; en ese instante vio 2 de 3 vivos, `UniformQuorumDistribution` le dio
       quórum y relanzó en nodo1 los vuelos de nodo2 (el quórum se evalúa caída por caída). Además, por el
       bug conocido, nodo1 no apaga los suyos, y la mayoría los relanza: hay duplicados en los dos lados.
       Nuestro quórum propio impide que los de la minoría escriban.
    2. **Al curar**, el CRDT del supervisor se fusiona (cada lado borra la entrada del original del
       otro) y el `Horde.Registry` mata a uno de cada par con `Process.exit(pid, {:name_conflict, …})`.
    3. **El perdedor queda huérfano.** Como sale con error (`Vuelo` es `:transient`, `Usuario`
       `:permanent`), el `ProcessesSupervisor` local lo reinicia con su id viejo, que ya no está en el
       CRDT: `set_child_pid` (`dynamic_supervisor_impl.ex:254`) no lo encuentra y no hace nada. El
       proceso atiende (se restaura bien desde las copias) pero el supervisor distribuido no lo conoce.
    4. **Entrada sin dueño colgada.** El traspaso de `:active` deja la entrada nueva "sin dueño"; nodo1
       la recibe cuando todavía no tiene quórum y Horde no la vuelve a evaluar (`update_process`,
       `dynamic_supervisor_impl.ex:487`: las entradas sin dueño solo se miran al llegar).
    5. **En la caída siguiente** del nodo del huérfano, Horde solo relanza lo que su CRDT dice que era
       de ese nodo: el vuelo da 404 para siempre (predicho y verificado). Las copias con los datos
       siguen en los otros nodos.
  - Pasa solo con **partición + curación + caída posterior** del nodo del huérfano; con `kill` solo no
    hay duplicados y el relanzamiento funciona. Afecta a los procesos del nodo aislado y a los que la
    minoría relanzó por la carrera. Por el código debería pasarles igual a usuarios e intereses (no
    verificado). No se reprodujo con un proyecto mínimo sin nuestro código. Reportes parecidos en Horde:
    issues #186 y #188 de `elixir-horde/horde`.
- **Detección de la partición: ~65 s.** Es el `net_ticktime` de Erlang (60 s por defecto). Mientras
  tanto, los pedidos a procesos del nodo aislado quedan colgados hasta su timeout. Con `kill` la
  detección es inmediata (el socket se cierra).
- **La minoría rechaza escrituras enseguida** (503 en ~1 s), antes y después de detectar la partición.
- **Las lecturas no piden quórum.** Con un solo nodo vivo (o en la minoría), `GET /api/vuelos/:id` da
  200 con el estado que tenga ese proceso, que puede estar viejo.
- **Primer pedido después de un `kill`: 10 s y 502 de nginx.** Probablemente nginx todavía tenía la
  IP del contenedor muerto (re-resuelve cada 5 s), esperó el `proxy_connect_timeout` (10 s) y devolvió
  502 (no verificado); el pedido siguiente ya fue a un nodo vivo.
- **Interés relanzado: aviso repetido confirmado.** Al matar el nodo del `InteresVuelo`, el vuelo
  apareció dos veces en `vuelos_coincidentes` (lo que dice la duda para los profes). Durante la
  partición el interés se reinició varias veces seguidas (`noproc` al leer un vuelo que todavía no se
  había relanzado) hasta que el vuelo volvió: es el let it crash decidido.

## Dudas para consultar con los profes

- Copia en todos los nodos con `call` a todas: cada nodo agregado encarece cada escritura.
- El vuelo más demandado es un único proceso: escalar en nodos no lo acelera.
- ¿Es aceptable que sacar nodos requiera un paso manual (función de baja) o un reinicio escalonado?
- **`InteresVuelo` sin copias.**

  *Qué es:* cuando un usuario dice "avisame si aparece un vuelo de EZE a COR en diciembre", se crea un
  proceso `InteresVuelo` (un `GenServer`), uno solo en todo el cluster, ubicado por Horde.

  *Qué guarda:* sus datos de arranque (id del interés, `usuario_id`, origen, destino, fecha y/o mes),
  que Horde replica en todos los nodos como parte de la definición del proceso; y en memoria,
  `vuelos_notificados` (vuelos de los que ya avisó) y `avisos_pendientes` (avisos que el `Usuario`
  todavía no aceptó).

  *Qué hace:* al arrancar se suscribe al tópico `ORIGEN:DESTINO:AAAA-MM` del PubSub distribuido y
  recorre los vuelos ya existentes de su ruta. Cada vuelo que coincide (nuevo o existente) se lo avisa
  al `Usuario`, que lo guarda con quórum en sus `vuelos_coincidentes` y manda el mail. Si el `Usuario`
  no está disponible, reintenta cada 1 s. Los intereses de un usuario se listan consultando el registry
  de Horde: el `Usuario` no tiene su propia lista.

  *Qué pasa si se cae su nodo:* Horde lo relanza en otro nodo con los mismos datos de arranque, pero con
  `vuelos_notificados` vacío. Vuelve a recorrer los vuelos de su ruta y avisa de nuevo: el usuario recibe
  el mail repetido y el vuelo aparece dos veces en sus vuelos coincidentes. Además, como el interés solo
  existe en Horde, si Horde perdiera el proceso (por ejemplo, si falla su `init` al relanzarlo) el interés
  desaparecería.

  *Pregunta:* ¿es aceptable este nivel de garantía para los intereses, o se espera la misma tolerancia a
  fallos que para vuelos y usuarios (copias con quórum)?

## Otros pendientes del TP (fuera de la distribución)

Documentación de arquitectura con diagrama y clientes de prueba (monitoreo y Docker ya están hechos).
Los tests automáticos no entran en el TP: no agregar nuevos, solo adaptar los existentes.
