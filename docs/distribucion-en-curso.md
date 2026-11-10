# Distribución: estado del diseño (en curso)

Documento de traspaso para retomar el trabajo, con cualquier persona o IA. Las decisiones están en
[`decisiones.md`](decisiones.md) (entradas del 2026-11-10); acá está el resumen, lo que falta decidir y
el plan de implementación. Las reglas de trabajo con IA siguen siendo las de [`AGENTS.md`](../AGENTS.md):
**cada punto abierto se consulta al humano, sin recomendar.**

**Estado al 2026-11-10:** diseño casi cerrado, **nada implementado todavía**. El código sigue siendo el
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
| Ubicación y registro | **Horde** (`Horde.Registry` + `Horde.DynamicSupervisor`), `members: :auto`, `UniformQuorumDistribution`. |
| Cluster | **libcluster** con estrategia **Gossip**. |
| Copias | Una copia en **cada nodo**: un Agent por vuelo/usuario por nodo. |
| Encontrar las copias | Un grupo **`:pg`** por vuelo/usuario, en un **scope propio**. El `Vuelo` consulta `:pg.get_members` en cada escritura (sin `:pg.monitor`). Se sacan los `Registry` de respaldos. |
| Versión | Campo `version` en el estado de `Vuelo` y `Usuario`; cada cambio la incrementa; un Agent ignora estados con versión menor o igual. |
| Escritura | `call` síncrono con el **estado completo** a **todas** las réplicas; recién después se contesta al cliente y se mandan los avisos/mails (el de compra confirmada se mueve después de replicar). |
| Réplica lenta/caída | Si vence el timeout, en esa escritura no se la espera; sigue en el grupo y la próxima escritura la pone al día. |
| Restauración | Un `Vuelo` relanzado por Horde pide el estado a **todos** los miembros del grupo y toma la versión más alta. |
| Nodo nuevo | Un **sincronizador** por nodo, **solo al arrancar**, recorre `:pg.which_groups` y crea los Agents faltantes copiando la versión más alta. El `Vuelo` no participa. |
| Agent caído en nodo vivo | Lo reinicia su supervisor (Agent **`:transient`**); en su `init` se une al grupo y copia la versión más alta. |
| Árbol por nodo | Supervisor **`:rest_for_one`**: scope `:pg` → supervisor de Agents → sincronizador. |
| `InteresVuelo` | **Solo Horde, sin copias.** Si cae un nodo, Horde lo relanza con sus argumentos; se pierde `vuelos_notificados` (un mail repetido es aceptable). |
| Puerto HTTP | Se calcula a partir del nombre del nodo. |

## Pendiente de decidir (consultar al humano)

1. **Conflicto `members: :auto` vs quórum (bloqueante).** Verificado en el código de Horde
   (`Horde.NodeListener` usa `Node.list([:visible, :this])` y en `:nodedown` saca al nodo;
   `UniformQuorumDistribution.has_quorum?` calcula vivos/miembros > 0.5 sobre esa lista). En una
   partición cada lado ve el 100 % de sus miembros vivos y **ninguno se apaga** → posible sobreventa.
   Opciones planteadas: mantener `:auto` y aceptar; lista fija de miembros; `NodeListener` propio que
   agrega nodos pero no los saca al desconectarse (baja manual); quórum propio en `Vuelo`/`Usuario`.
2. **Timeout** de la escritura (réplica lenta) y de la restauración (miembro que no contesta): ¿5 s
   (default de `call`)? ¿El mismo para ambos?
3. **Nombre del scope `:pg`** (se propuso `AlwaysThursday.Replicas` como ejemplo, sin confirmar).
4. **Regla del puerto por nombre de nodo** (opciones: número final del `--sname` + 4000, o hash del
   nombre en 4000–4999; sin nombre → 4000).
5. **Configuración de Gossip**: defaults de libcluster u otros.
6. **Motivos**: casi todas las decisiones del 2026-11-10 tienen "Motivo: pendiente". Son las que hay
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

## Otros pendientes del TP (fuera de la distribución)

Monitoreo de picos, documentación de arquitectura con diagrama, clientes de prueba, Docker (opcional).
Los tests automáticos no entran en el TP: no agregar nuevos, solo adaptar los existentes.
