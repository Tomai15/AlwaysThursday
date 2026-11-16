# Distribución: estado del diseño (en curso)

Documento de traspaso para retomar el trabajo, con cualquier persona o IA. Las decisiones están en
[`decisiones.md`](decisiones.md) (entradas del 2026-11-10); acá está el resumen, lo que falta decidir y
el plan de implementación. Las reglas de trabajo con IA siguen siendo las de [`AGENTS.md`](../AGENTS.md):
**cada punto abierto se consulta al humano, sin recomendar.**

**Estado al 2026-11-15:** diseño y decisiones de implementación casi cerrados (faltan los puntos de abajo), **nada implementado todavía**. El código sigue siendo el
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
| Restauración | Un `Vuelo` relanzado por Horde pide el estado a **todos** los miembros del grupo y toma la versión más alta. Grupo vacío = nuevo. Tienen que contestar copias de **más de la mitad** de los miembros (quórums que se intersecan). Qué hace el `init` si no se junta: **en consulta** (ver pendientes). |
| Nodo nuevo | Un **sincronizador** por nodo, **solo al arrancar**, recorre `:pg.which_groups` y crea los Agents faltantes copiando la versión más alta. El `Vuelo` no participa. |
| Agent caído en nodo vivo | Lo reinicia su supervisor (Agent **`:transient`**); en su `init` se une al grupo y copia la versión más alta. |
| Árbol por nodo | `CopiasRootSupervisor` (`:rest_for_one`): scope `AlwaysThursday.GruposDeCopias` → `CopiasEntidadesSupervisor` (`:one_for_one`) → `VueloRespaldoRootSupervisor` y `UsuarioRespaldoRootSupervisor` (cada uno `:rest_for_one`: supervisor de respaldos → `VueloSincronizador`/`UsuarioSincronizador`). |
| `InteresVuelo` | **Solo Horde, sin copias.** Si cae un nodo, Horde lo relanza con sus argumentos; se pierde `vuelos_notificados` (un mail repetido es aceptable). |
| Puerto HTTP | Número final del nombre del nodo + 4000 (`nodo2@...` → 4002); sin nombre o sin número → 4000. |

## Pendiente de decidir (consultar al humano)

**Se decidió implementar todo de una vez** (no por etapas), así que primero se cierran todas las
decisiones y recién después se escribe el código. Orden para retomar:

1. **EN CONSULTA, retomar acá: qué hace el `init` del `Vuelo`/`Usuario` si la restauración no junta
   mayoría.** Reabre "Restauración con quórum" del 2026-11-15, que decía "el `init` falla y Horde lo
   reintenta": se verificó que Horde **no** lo reintenta y el proceso se pierde para siempre (ver
   hallazgos del 2026-11-15). Opciones planteadas:
   - el `init` nunca falla: arranca en estado "restaurando", restaura en `handle_continue`, reintenta
     con `Process.send_after` y contesta error a reservas/compras mientras tanto (falta: intervalo y
     qué error);
   - el `init` se bloquea reintentando (bloquea al supervisor Horde de todo el nodo);
   - dejarlo como está (verificado: el vuelo y sus reservas se pierden).
2. **`max_restarts`/`max_seconds` de `HordeVueloSupervisor` y `HordeUsuarioSupervisor`**: ya se decidió
   "más alto que el default", falta el valor. El usuario pidió un **análisis** (no una recomendación)
   de qué valor conviene y por qué. Ya se le dio: el número solo importa para crashes de procesos ya
   corriendo (escenario B: tasa de crashes tolerada por segundo durante un pico); los relanzamientos
   por caída o rebalanceo no cuentan (verificado). Si el `init` deja de fallar (punto 1), desaparece
   el escenario de restauración que falla en el acto. Rehacer el análisis con la respuesta del punto 1.
3. **Motivos**: casi todas las decisiones del 2026-11-10 tienen "Motivo: pendiente". Del 2026-11-14
   faltan: quórum propio (preguntar si vale la frase "prefiero perder disponibilidad y mantener lo mas
   posible la consistencia") y "cuentan las réplicas que confirmaron". Del 2026-11-15 faltan casi
   todas (versión, error sin mayoría, scope, puerto, estructura por entidad, copias al crear,
   restauración con quórum, nombres Horde, árbol, `:active` en los tres, lápida, reintento 100 ms,
   baja en la fachada, monitoreo). Son las que hay que defender en la entrega (CAP).

### Detalles menores a confirmar durante la implementación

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

## Dudas para consultar con los profes

- Copia en todos los nodos con `call` a todas: cada nodo agregado encarece cada escritura.
- El vuelo más demandado es un único proceso: escalar en nodos no lo acelera.
- ¿Es aceptable que sacar nodos requiera un paso manual (función de baja) o un reinicio escalonado?

## Otros pendientes del TP (fuera de la distribución)

Monitoreo de picos, documentación de arquitectura con diagrama, clientes de prueba, Docker (opcional).
Los tests automáticos no entran en el TP: no agregar nuevos, solo adaptar los existentes.
