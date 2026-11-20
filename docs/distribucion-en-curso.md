# Distribución: estado del diseño (en curso)

Documento de traspaso para retomar el trabajo, con cualquier persona o IA. Las decisiones están en
[`decisiones.md`](decisiones.md) (entradas del 2026-11-10); acá está el resumen, lo que falta decidir y
el plan de implementación. Las reglas de trabajo con IA siguen siendo las de [`AGENTS.md`](../AGENTS.md):
**cada punto abierto se consulta al humano, sin recomendar.**

**Estado al 2026-11-19:** diseño y decisiones de implementación casi cerrados (faltan los puntos de abajo), **nada implementado todavía**. El código sigue siendo el
de un solo nodo (gemelos `VueloRespaldo`/`UsuarioRespaldo` locales, actualizados con cast).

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
| Horde | Uno por entidad, prefijo `Horde`: `HordeVueloRegistry`, `HordeVueloSupervisor`, `HordeUsuarioRegistry`, `HordeUsuarioSupervisor`, `HordeInteresVueloRegistry`, `HordeInteresVueloSupervisor`. `process_redistribution: :active` en los tres supervisores. Presupuesto de reinicios más alto en vuelos y usuarios (valor pendiente). |
| Cierre del vuelo | **Lápida**: escribe con quórum el estado marcado como cerrado, después detiene las copias. Sin mayoría: queda "cerrando", rechaza pedidos y reintenta **cada 1 s**. Copias, sincronizador y restauración ignoran/terminan ante un estado cerrado. |
| Baja de nodos | `AlwaysThursday.dar_de_baja_nodo(nodo)` en la fachada: `Horde.Cluster.set_members` sin el nodo en los seis módulos Horde. |
| Monitoreo | `AlwaysThursday.Monitoreo.MonitorDeCarga`, uno por nodo: requests/s, duración promedio, vuelos y usuarios del nodo, procesos y run queue; reporta cada **5 s**; pico = más de **50 requests/s**; `GET /monitoreo` junta los resúmenes de todo el cluster. |
| Restauración | Un `Vuelo` relanzado por Horde pide el estado a **todos** los miembros del grupo y toma la versión más alta. Grupo vacío = nuevo. Tienen que contestar copias de **más de la mitad** de los miembros (quórums que se intersecan). Si no se junta: el `init` **no falla**, el proceso queda "restaurando" (restaura en `handle_continue`), reintenta **cada 1 s** y contesta a todo el mismo error que una escritura sin mayoría. |
| Aviso de interés a un `Usuario` no disponible | Si el `Usuario` contesta error, el `InteresVuelo` reintenta **cada 1 s** hasta que lo acepte; recién ahí marca el vuelo como notificado. Si el `call` sale (timeout, `noproc`): let it crash, y el escaneo al reiniciar reenvía el aviso. En el escaneo se saltean los vuelos que contestan error. |
| Nodo nuevo | Un **sincronizador** por nodo, **solo al arrancar**, recorre `:pg.which_groups` y crea los Agents faltantes copiando la versión más alta. El `Vuelo` no participa. |
| Agent caído en nodo vivo | Lo reinicia su supervisor (Agent **`:transient`**); en su `init` se une al grupo y copia la versión más alta. |
| Árbol por nodo | `CopiasRootSupervisor` (`:rest_for_one`): scope `AlwaysThursday.GruposDeCopias` → `CopiasEntidadesSupervisor` (`:one_for_one`) → `VueloRespaldoRootSupervisor` y `UsuarioRespaldoRootSupervisor` (cada uno `:rest_for_one`: supervisor de respaldos → `VueloSincronizador`/`UsuarioSincronizador`). |
| `InteresVuelo` | **Solo Horde, sin copias.** Si cae un nodo, Horde lo relanza con sus argumentos; se pierde `vuelos_notificados` (un mail repetido es aceptable). |
| Puerto HTTP | Número final del nombre del nodo + 4000 (`nodo2@...` → 4002); sin nombre o sin número → 4000. |

## Pendiente de decidir (consultar al humano)

**Se decidió implementar todo de una vez** (no por etapas), así que primero se cierran todas las
decisiones y recién después se escribe el código. Orden para retomar:

1. **EN CONSULTA, retomar acá: `max_restarts`/`max_seconds` de `HordeVueloSupervisor` y
   `HordeUsuarioSupervisor`.** Ya se decidió "más alto que el default" (3 en 5 s); falta el valor (puede
   ser distinto para cada uno) y el motivo. El usuario pidió un **análisis**, no una recomendación. Ya se
   le dio el análisis actualizado (2026-11-19), resumido:
   - Si se agota, cae **todo** el Horde de esa entidad en el nodo (el `ProcessesSupervisor` está envuelto
     en un `:one_for_all` con `max_restarts: 0`), con todos sus vuelos/usuarios y su CRDT.
   - Solo consumen presupuesto los crashes de procesos **ya corriendo**. No consumen: relanzamientos por
     caída de nodo o `:active` (verificado), restauración sin mayoría (el `init` ya no falla), escritura
     sin mayoría (contesta error).
   - Fuentes de crashes: bugs; `exit` no atrapados dentro del `Vuelo` (depende de cómo se implemente la
     ronda de `call` en paralelo a las copias, decisión de implementación todavía abierta); algo
     compartido del nodo que se rompe (por ejemplo el scope `:pg`, que lo levanta `CopiasRootSupervisor`).
   - Escenarios: (1) bug en un vuelo con reintentos de clientes (pico de 50 req/s × 10 % ≈ 5 crashes/s):
     si escala, reinicia también los vuelos sanos del nodo y el bug sigue; (2) algo compartido roto:
     cientos de crashes a la vez, escalar no lo arregla; (3) transitorio: cualquier valor lo tolera.
   - Opciones planteadas (sin orden): moderado (~100 en 10 s, como `EnvioMailSupervisor`); proporcional a
     los procesos por nodo; prácticamente sin límite (no escala nunca, pero un bucle de crashes no tiene
     freno).
2. **Motivos de lo decidido el 2026-11-19** que faltan: `init` "restaurando" (opción A), reintento de la
   restauración cada 1 s, mismo error que escritura sin mayoría, reintento del aviso del `InteresVuelo`.
3. **Motivos**: casi todas las decisiones del 2026-11-10 tienen "Motivo: pendiente". Del 2026-11-14
   faltan: quórum propio (preguntar si vale la frase "prefiero perder disponibilidad y mantener lo mas
   posible la consistencia") y "cuentan las réplicas que confirmaron". Del 2026-11-15 faltan casi
   todas (versión, error sin mayoría, scope, puerto, estructura por entidad, copias al crear,
   restauración con quórum, nombres Horde, árbol, `:active` en los tres, lápida, reintento 100 ms,
   baja en la fachada, monitoreo). Son las que hay que defender en la entrega (CAP).
4. **Escritura rechazada que resucita** (detectado 2026-11-19, sin consultar todavía): si una escritura
   sin mayoría quedó guardada en alguna copia (por ejemplo la local) y el nodo del `Vuelo` se cae antes
   de la próxima escritura, la restauración toma esa versión más alta: al cliente se le contestó error
   pero la reserva aparece. No es sobreventa (se validó contra los asientos), pero contradice la respuesta.
5. **Orden en la raíz** (sin decidir): posición de `Cluster.Supervisor` (libcluster), `CopiasRootSupervisor`
   y `MonitorDeCarga`; si `HordeInteresVueloRegistry`/`HordeInteresVueloSupervisor` van dentro de
   `InteresVueloRootSupervisor` o en la raíz.
6. **Sincronizador y Gossip** (detectado 2026-11-19): Gossip conecta los nodos de forma asíncrona; si el
   sincronizador de un nodo nuevo corre antes de conectarse, no ve grupos `:pg` y, como corre solo al
   arrancar, el nodo queda sin copias.

### Detalles menores a confirmar durante la implementación

- Campo del estado del `InteresVuelo` para los avisos pendientes de reintento.
- Cómo se implementa la ronda de `call` en paralelo a las copias (y si un `exit` de una copia caída
  crashea al `Vuelo`): es una decisión, consultarla antes de escribirla.
- Escaneo de `InteresVuelo` y listado de intereses del `Usuario`: pasan de `Registry.select` a
  `Horde.Registry.select` (mismo formato de match spec; cambio mecánico salvo sorpresa).
- La fachada verifica existencia con `Registry.lookup` → `Horde.Registry.lookup`.
- Campo de la lápida en el estado (por ejemplo `cerrado: true`) y error que se contesta mientras el
  vuelo está "cerrando".
- Dependencias a agregar: `horde` 0.10.0 y `libcluster`.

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

## Dudas para consultar con los profes

- Copia en todos los nodos con `call` a todas: cada nodo agregado encarece cada escritura.
- El vuelo más demandado es un único proceso: escalar en nodos no lo acelera.
- ¿Es aceptable que sacar nodos requiera un paso manual (función de baja) o un reinicio escalonado?

## Otros pendientes del TP (fuera de la distribución)

Monitoreo de picos, documentación de arquitectura con diagrama, clientes de prueba, Docker (opcional).
Los tests automáticos no entran en el TP: no agregar nuevos, solo adaptar los existentes.
