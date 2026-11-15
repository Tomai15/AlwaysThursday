# Distribución: estado del diseño (en curso)

Documento de traspaso para retomar el trabajo, con cualquier persona o IA. Las decisiones están en
[`decisiones.md`](decisiones.md) (entradas del 2026-11-10); acá está el resumen, lo que falta decidir y
el plan de implementación. Las reglas de trabajo con IA siguen siendo las de [`AGENTS.md`](../AGENTS.md):
**cada punto abierto se consulta al humano, sin recomendar.**

**Estado al 2026-11-14:** diseño casi cerrado, **nada implementado todavía**. El código sigue siendo el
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
| Cluster | **libcluster** con estrategia **Gossip**. |
| Copias | Una copia en **cada nodo**: un Agent por vuelo/usuario por nodo. |
| Encontrar las copias | Un grupo **`:pg`** por vuelo/usuario, en un **scope propio**. El `Vuelo` consulta `:pg.get_members` en cada escritura (sin `:pg.monitor`). Se sacan los `Registry` de respaldos. |
| Versión | Campo `version` en el estado de `Vuelo` y `Usuario`; cada cambio la incrementa; un Agent ignora estados con versión menor o igual. |
| Escritura | `call` síncrono con el **estado completo** a **todas** las réplicas; recién después se contesta al cliente y se mandan los avisos/mails (el de compra confirmada se mueve después de replicar). |
| Réplica lenta/caída | Si vence el timeout, en esa escritura no se la espera **siempre que quede mayoría**; sigue en el grupo y la próxima escritura la pone al día. |
| Restauración | Un `Vuelo` relanzado por Horde pide el estado a **todos** los miembros del grupo y toma la versión más alta. |
| Nodo nuevo | Un **sincronizador** por nodo, **solo al arrancar**, recorre `:pg.which_groups` y crea los Agents faltantes copiando la versión más alta. El `Vuelo` no participa. |
| Agent caído en nodo vivo | Lo reinicia su supervisor (Agent **`:transient`**); en su `init` se une al grupo y copia la versión más alta. |
| Árbol por nodo | Supervisor **`:rest_for_one`**: scope `:pg` → supervisor de Agents → sincronizador. |
| `InteresVuelo` | **Solo Horde, sin copias.** Si cae un nodo, Horde lo relanza con sus argumentos; se pierde `vuelos_notificados` (un mail repetido es aceptable). |
| Puerto HTTP | Se calcula a partir del nombre del nodo. |

## Pendiente de decidir (consultar al humano)

1. **Versionado de escrituras rechazadas (EN CONSULTA, retomar acá).** Con el quórum propio, una
   escritura rechazada puede haber quedado guardada en alguna réplica. Con "versión = contador, el
   Agent ignora menor o igual" aparecen dos fallas: (caso 1, sin partición) la siguiente escritura
   válida reutiliza el número y la réplica que guardó la rechazada la ignora; (caso 2, partición
   `{a} | {b, c}`) el `Vuelo` relanzado en la mayoría numera desde la misma base y quedan dos
   versiones iguales con distinto contenido. Opciones planteadas:
   - no reutilizar el contador (sube aunque se rechace): resuelve solo el caso 1;
   - versión `{época, contador}` sin reutilizar el contador: al arrancar/relanzar, el `Vuelo` toma la
     época más alta vista en la restauración + 1; se compara primero la época. Resuelve los dos casos
     y además "cerca" (fencing) al proceso viejo que Horde no apagó. Contra: más complejo; empate de
     épocas en relanzamientos simultáneos (desempatar con el nombre del nodo);
   - deshacer explícito (mandar el estado anterior con versión nueva): no resuelve el caso 2.
   Ya se le explicó al usuario con tablas paso a paso por qué la época resuelve el caso 2.
   **Después:** ante un timeout el resultado es *incierto* (una réplica pudo guardar sin que llegue
   la respuesta): decidir qué se le dice al cliente ("rechazada" o "consultá tu reserva").
2. **Timeout** de la escritura (réplica lenta) y de la restauración (miembro que no contesta): ¿5 s
   (default de `call`)? ¿El mismo para ambos?
3. **Nombre del scope `:pg`** (se propuso `AlwaysThursday.Replicas` como ejemplo, sin confirmar).
4. **Regla del puerto por nombre de nodo** (opciones: número final del `--sname` + 4000, o hash del
   nombre en 4000–4999; sin nombre → 4000).
5. **Configuración de Gossip**: defaults de libcluster u otros.
6. **Motivos**: casi todas las decisiones del 2026-11-10 tienen "Motivo: pendiente". Del 2026-11-14
   faltan: quórum propio (preguntar si vale la frase "prefiero perder disponibilidad y mantener lo mas
   posible la consistencia") y "cuentan las réplicas que confirmaron". Son las que hay
   que defender en la entrega (CAP), conviene completarlas.

### Decisiones de implementación que todavía no se plantearon

- Nombres de módulos nuevos/renombrados (sincronizador, supervisor `:rest_for_one`, Horde registry y
  supervisores) y su API pública.
- `max_restarts`/`max_seconds` del supervisor de Agents y de los Horde supervisors.
- Cómo hace `InteresVuelo` el escaneo inicial con `Horde.Registry.select` (hoy usa
  `Registry.select` sobre `VueloRegistry` con el valor `{origen, destino}`), y cómo lista el `Usuario`
  sus intereses (hoy `Registry.select` sobre `InteresVueloRegistry`).
- La fachada (`lib/always_thursday.ex`) verifica existencia con `Registry.lookup` → pasar a Horde.
- Cierre del vuelo: detener los Agents de **todos** los nodos (hoy `VueloRespaldo.detener` solo el local).
- Qué pasa con el reintento cada 100 ms de crear el gemelo (decisión del 2026-11-07) en el nuevo esquema.
- Monitoreo de picos de carga (requisito de la consigna, todavía sin tratar).
- Nombre, módulo y API de la función de baja de nodos (llama a `Horde.Cluster.set_members`).
- Rebalanceo: un nodo que vuelve o se suma solo recibe procesos **nuevos** (Horde usa
  `process_redistribution: :passive` por defecto); ¿se deja así o `:active`?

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

## Dudas para consultar con los profes

- Copia en todos los nodos con `call` a todas: cada nodo agregado encarece cada escritura.
- El vuelo más demandado es un único proceso: escalar en nodos no lo acelera.
- ¿Es aceptable que sacar nodos requiera un paso manual (función de baja) o un reinicio escalonado?

## Otros pendientes del TP (fuera de la distribución)

Monitoreo de picos, documentación de arquitectura con diagrama, clientes de prueba, Docker (opcional).
Los tests automáticos no entran en el TP: no agregar nuevos, solo adaptar los existentes.
