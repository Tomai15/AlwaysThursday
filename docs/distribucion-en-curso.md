# Distribución: estado del diseño (en curso)

Documento de traspaso para retomar el trabajo, con cualquier persona o IA. Las decisiones están en
[`decisiones.md`](decisiones.md) (entradas del 2026-11-10); acá está el resumen, lo que falta decidir y
el plan de implementación. Las reglas de trabajo con IA siguen siendo las de [`AGENTS.md`](../AGENTS.md):
**cada punto abierto se consulta al humano, sin recomendar.**

**Estado al 2026-11-22:** **distribución implementada** (sin `MonitorDeCarga` ni `GET /monitoreo`, que
faltan consultar). El cluster corre en Docker (`docker compose up --build`, nodos `nodo1..3`, API en
`localhost:4001..4003`) porque Gossip no funciona con varios nodos en una misma PC con Windows.
`mix test`: 16 de 16. Verificado con los 3 contenedores: formación del cluster por Gossip, copias en
los 3 nodos, caída del nodo del vuelo (Horde lo relanza y se restaura con la reserva), vuelta del nodo
(el sincronizador recrea las copias y `:active` le devuelve el vuelo) y rechazo con 503 sin mayoría.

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
| Membresía de Horde | **Lista fija** en la config (`members: [...]`). Alta: levantar el nodo con la config extendida (se propaga sin reiniciar a los demás, verificado). Baja: una función que llama a `Horde.Cluster.set_members` sin ese nodo. |
| Partición de red | **Quórum propio** en `Vuelo`/`Usuario`: una escritura se confirma solo si la **guardaron** réplicas (incluida la local) de más de la mitad de los miembros de Horde (lista fija, incluidos los muertos). |
| Distribución de Horde | Se mantiene **`UniformQuorumDistribution`**: la minoría no crea ni relanza procesos (aunque por el bug no apaga los que ya tiene). |
| Cluster | **libcluster** con estrategia **Gossip**, configuración por defecto. |
| Copias | Una copia en **cada nodo**: un Agent por vuelo/usuario por nodo. |
| Encontrar las copias | Un grupo **`:pg`** por vuelo/usuario, en un **scope propio** (`AlwaysThursday.GruposDeCopias`). El `Vuelo` consulta `:pg.get_members` en cada escritura (sin `:pg.monitor`). Se sacan los `Registry` de respaldos. |
| Versión | `{época, nodo, contador}` en el estado de `Vuelo` y `Usuario`, comparada en ese orden. Al arrancar/relanzarse: época más alta vista en la restauración + 1, con el nodo propio. El contador sube en cada escritura **aunque se rechace**. Un Agent ignora estados con versión menor o igual (fencing del proceso viejo). |
| Escritura | `call` síncrono con el **estado completo** a **todas** las réplicas; recién después se contesta al cliente y se mandan los avisos/mails (el de compra confirmada se mueve después de replicar). |
| Réplica lenta/caída | Si vence el timeout, en esa escritura no se la espera **siempre que quede mayoría**; sigue en el grupo y la próxima escritura la pone al día. |
| Escritura sin mayoría (timeout) | Se le contesta **error** al cliente como a cualquier rechazo; el `Vuelo` no aplica el cambio. |
| Timeouts | Escritura: **1 s** (ronda de `call` en paralelo a las réplicas). Restauración: **5 s**. `call` del cliente al `Vuelo`/`Usuario`: **6 s**. |
| Estructura | Todo **separado por entidad**: `VueloRespaldo`/`UsuarioRespaldo` adaptados; la lógica de quórum/versión/restauración vive dentro de `Vuelo` y de `Usuario` (duplicada a propósito). |
| Creación de copias | **Solo al crear**: el `init` arranca una copia en cada nodo conectado (`Node.list()` + el propio) y esa es la primera escritura con quórum. Sin reintento cada 100 ms: si falla un nodo, no vota. |
| Horde | Uno por entidad, prefijo `Horde`: `HordeVueloRegistry`, `HordeVueloSupervisor`, `HordeUsuarioRegistry`, `HordeUsuarioSupervisor`, `HordeInteresVueloRegistry`, `HordeInteresVueloSupervisor`. `process_redistribution: :active` en vuelos y usuarios, **`:passive` en intereses** (2026-11-22). Presupuesto de reinicios de vuelos y usuarios **prácticamente sin límite** (número muy alto; no se cae el Horde del nodo por un vuelo roto). |
| Cierre del vuelo | **Lápida**: escribe con quórum el estado marcado como cerrado, después detiene las copias. Sin mayoría: queda "cerrando", rechaza pedidos y reintenta **cada 1 s**. Copias, sincronizador y restauración ignoran/terminan ante un estado cerrado. |
| Baja de nodos | `AlwaysThursday.dar_de_baja_nodo(nodo)` en la fachada: `Horde.Cluster.set_members` sin el nodo en los seis módulos Horde. |
| Monitoreo | `AlwaysThursday.Monitoreo.MonitorDeCarga`, uno por nodo: requests/s, duración promedio, vuelos y usuarios del nodo, procesos y run queue; reporta cada **5 s**; pico = más de **50 requests/s**; `GET /monitoreo` junta los resúmenes de todo el cluster. |
| Restauración | Un `Vuelo` relanzado por Horde pide el estado a **todos** los miembros del grupo y toma la versión más alta. Grupo vacío = nuevo. Tienen que contestar copias de **más de la mitad** de los miembros (quórums que se intersecan). Si no se junta: el `init` **no falla**, el proceso queda "restaurando" (restaura en `handle_continue`), reintenta **cada 1 s** y contesta a todo el mismo error que una escritura sin mayoría. |
| Aviso de interés a un `Usuario` no disponible | Si el `Usuario` contesta error, el `InteresVuelo` reintenta **cada 1 s** hasta que lo acepte; recién ahí marca el vuelo como notificado. Si el `call` sale (timeout, `noproc`): let it crash, y el escaneo al reiniciar reenvía el aviso. En el escaneo se saltean los vuelos que contestan error. |
| Nodo nuevo | Un **sincronizador** por nodo, **al arrancar y en cada `:nodeup`** (2026-11-22), recorre `:pg.which_groups` y crea los Agents faltantes copiando la versión más alta. El `Vuelo` no participa. |
| Agent caído en nodo vivo | Lo reinicia su supervisor (Agent **`:transient`**); en su `init` se une al grupo y copia la versión más alta. |
| Árbol por nodo | `CopiasRootSupervisor` (`:rest_for_one`): scope `AlwaysThursday.GruposDeCopias` → `CopiasEntidadesSupervisor` (`:one_for_one`) → `VueloRespaldoRootSupervisor` y `UsuarioRespaldoRootSupervisor` (cada uno `:rest_for_one`: supervisor de respaldos → `VueloSincronizador`/`UsuarioSincronizador`). |
| `InteresVuelo` | **Solo Horde, sin copias.** Sus Horde van dentro de `InteresVueloRootSupervisor` (`:rest_for_one`: PubSub → `HordeInteresVueloRegistry` → `HordeInteresVueloSupervisor`). Si cae un nodo, Horde lo relanza con sus argumentos; se pierde `vuelos_notificados` (un mail repetido es aceptable). |
| Puerto HTTP | Número final del nombre del nodo + 4000 (`nodo2@...` → 4002); sin nombre o sin número → 4000. |

## Pendiente de decidir (consultar al humano)

**Estado 2026-11-22: diseño cerrado salvo los motivos (puntos 2 y 3) y los detalles menores de abajo.**
**Se decidió implementar todo de una vez** (no por etapas), así que primero se cierran todas las
decisiones y recién después se escribe el código. Orden para retomar:

1. ~~`max_restarts`/`max_seconds`~~ **Decidido 2026-11-22:** prácticamente sin límite en
   `HordeVueloSupervisor` y `HordeUsuarioSupervisor` (ver decisiones.md).
2. **(Postergado 2026-11-22, se completan al final) Motivos de lo decidido el 2026-11-19** que faltan: `init` "restaurando" (opción A), reintento de la
   restauración cada 1 s, mismo error que escritura sin mayoría, reintento del aviso del `InteresVuelo`.
3. **Motivos**: casi todas las decisiones del 2026-11-10 tienen "Motivo: pendiente". Del 2026-11-14
   faltan: quórum propio (preguntar si vale la frase "prefiero perder disponibilidad y mantener lo mas
   posible la consistencia") y "cuentan las réplicas que confirmaron". Del 2026-11-15 faltan casi
   todas (versión, error sin mayoría, scope, puerto, estructura por entidad, copias al crear,
   restauración con quórum, nombres Horde, árbol, `:active` en los tres, lápida, reintento 100 ms,
   baja en la fachada, monitoreo). Son las que hay que defender en la entrega (CAP).
4. ~~Escritura rechazada que resucita~~ **Decidido 2026-11-22:** se acepta y se documenta (el error sin
   mayoría significa "puede o no haberse aplicado"; ver decisiones.md).
5. ~~Orden en la raíz~~ **Decidido 2026-11-22:** libcluster primero, `MonitorDeCarga` después; Horde de intereses
   dentro de `InteresVueloRootSupervisor` con `:passive`; presupuesto default (motivos de 5a y 5b pendientes).
6. ~~Sincronizador y Gossip~~ **Decidido 2026-11-22:** al arrancar y en cada `:nodeup` (motivo pendiente).
7. ~~Carrera `:nodeup`/`:pg`~~ **Decidido 2026-11-22:** recorre enseguida y otra vez 5 s después.
8. ~~Ronda de escritura~~ **Decidido 2026-11-22:** `Task.Supervisor.async_stream_nolink`.
9. ~~`Task.Supervisor` de la ronda~~ **Decidido 2026-11-22:** uno por entidad (`VueloTareasSupervisor`,
   `Usuario.UsuarioTareasSupervisor`), en la raíz antes de `CopiasRootSupervisor`; escritura, restauración y
   sincronizador leen/escriben las copias con `async_stream_nolink`; segundo pase del sincronizador a los 5 s.

### Detalles menores a confirmar durante la implementación

- Escaneo de `InteresVuelo` y listado de intereses del `Usuario`: pasan de `Registry.select` a
  `Horde.Registry.select` (mismo formato de match spec; cambio mecánico salvo sorpresa).
- La fachada verifica existencia con `Registry.lookup` → `Horde.Registry.lookup`.
- Dependencias: `{:horde, "0.10.0"}` y `{:libcluster, "3.4.1"}`, exactas.
- Lista de miembros: `nodo1..nodo3@PC-masterRaceV2` en `config/dev.exs`; `[:nonode@nohost]` en `config/test.exs`.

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
  busca y no lo encuentra. Lo mismo puede dar un 404 falso al reservar justo después de crear. **Sin
  decidir.**
- **El `init` de un hijo de Horde corre dentro del proceso del supervisor Horde.** Por eso el `Vuelo`
  y el `Usuario` le piden la lista de miembros al registry (`HordeVueloRegistry`) y no al supervisor:
  pedírsela al supervisor desde el `init` lo bloquearía.
- **Riesgo "grupo vacío = nuevo":** si un `Vuelo` se relanza en un nodo cuya vista de `:pg` todavía
  no tiene el grupo (por ejemplo, recién conectado), se crearía como vuelo nuevo con los asientos
  iniciales. No se vio en las pruebas. **Sin consultar.**
- **Gossip no funciona con varios nodos en una misma PC con Windows** (`:eaddrinuse` en el puerto UDP
  45892): se resolvió corriendo los nodos en Docker.

## Dudas para consultar con los profes

- Copia en todos los nodos con `call` a todas: cada nodo agregado encarece cada escritura.
- El vuelo más demandado es un único proceso: escalar en nodos no lo acelera.
- ¿Es aceptable que sacar nodos requiera un paso manual (función de baja) o un reinicio escalonado?

## Otros pendientes del TP (fuera de la distribución)

Monitoreo de picos, documentación de arquitectura con diagrama, clientes de prueba, Docker (opcional).
Los tests automáticos no entran en el TP: no agregar nuevos, solo adaptar los existentes.
