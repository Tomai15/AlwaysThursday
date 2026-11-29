# Sintaxis de Elixir usada en el proyecto

Guía para leer el código del repo. Cada construcción tiene un ejemplo sacado del propio proyecto.

Por decisión del equipo, el código evita el azúcar sintáctico que cuesta leer (`|>`, `with … <-`,
captura con `&`) y usa nombres largos. Al final hay una sección que explica esas construcciones por si
aparecen en documentación o ejemplos de internet.

---

## 1. Módulos y funciones

### `defmodule Nombre do … end`
Define un módulo (un grupo de funciones). Los puntos del nombre son solo parte del nombre; no crean
jerarquía real.

```elixir
defmodule AlwaysThursday.Usuario.Usuario do
  ...
end
```

### `def` y `defp`
`def` define una función **pública** (se puede llamar desde otros módulos). `defp` define una
**privada** (solo desde el mismo módulo).

```elixir
def crear_usuario() do          # AlwaysThursday.crear_usuario()
  UsuarioSupervisor.start_usuario()
end

defp leer_texto(parametros, nombre_campo, errores) do   # solo dentro del controlador
  ...
end
```

En Elixir **no hay `return`**: una función devuelve el valor de su última expresión.

### Forma corta `, do:`
Una función de una sola línea se puede escribir sin `do … end`:

```elixir
defp fecha_a_texto(fecha), do: Date.to_iso8601(fecha)
# es lo mismo que:
defp fecha_a_texto(fecha) do
  Date.to_iso8601(fecha)
end
```

### Varias cláusulas de una misma función
Una función puede tener varias definiciones. Elixir prueba de arriba hacia abajo y usa la primera
cuyo patrón de parámetros coincide (ver "pattern matching" más abajo).

```elixir
defp fecha_a_texto(nil), do: nil                          # si llega nil
defp fecha_a_texto(fecha), do: Date.to_iso8601(fecha)     # cualquier otra cosa
```

Así están escritos también los `handle_call` de los GenServer: una cláusula por cada mensaje.

**Recursión**: una función que se llama a sí misma, con una cláusula que corta. En `Vuelo`,
`asignar_cualquiera/3` asigna un asiento y se vuelve a llamar con uno menos; cuando llega a 0 usa
la primera cláusula y termina:

```elixir
defp asignar_cualquiera(0, _asientos_disponibles, asientos_asignados) do
  {:ok, asientos_asignados}
end

defp asignar_cualquiera(cantidad_restante, asientos_disponibles, asientos_asignados) do
  # ... elige un tipo al azar y actualiza los mapas ...
  asignar_cualquiera(cantidad_restante - 1, disponibles_actualizados, asignados_actualizados)
end
```

### Nombres que terminan en `?`
Por convención, una función que devuelve `true` o `false` termina en `?`: `vuelo_existe?/1` en la
fachada, `quedan_asientos?/1` en `Vuelo`, `Map.has_key?/2`. El `?` es parte del nombre, no un operador.

### Aridad: `nombre/2`
En la documentación las funciones se nombran con su cantidad de parámetros: `agregar_interes/2` es
la función `agregar_interes` que recibe 2 parámetros. `crear_usuario/0` no recibe ninguno.

### Parámetros con valor por defecto: `\\`
```elixir
defp esperar_hasta(condicion, intentos_restantes \\ 100) do
```
Si se llama `esperar_hasta(condicion)`, `intentos_restantes` vale `100`.

### `__MODULE__`
Es el nombre del módulo actual. En `UsuarioSupervisor`, `__MODULE__` es
`AlwaysThursday.Usuario.UsuarioSupervisor`.

### Atributos: `@moduledoc`, `@doc`, `@spec`
- `@moduledoc """ … """` documenta el módulo. `"""` es un texto de varias líneas.
- `@spec` declara los tipos de una función (documentación; no se chequea al ejecutar).
- `@nombre valor` con un nombre propio es una **constante del módulo**. En los tests de la API,
  `@endpoint AlwaysThursdayWeb.Endpoint` le dice a `Phoenix.ConnTest` a qué Endpoint mandar los
  requests. En `Vuelo`, `@tipos_de_asiento [:ventana, :pasillo, :centro]` es la lista de tipos que
  recorren las funciones de compra.

### `use`, `alias`, `import`
- `use GenServer` / `use Phoenix.Controller, formats: [:json]`: "trae" comportamiento de otro
  módulo (le agrega funciones al nuestro). Por eso los controladores tienen `json/2` y `put_status/2`.
- `alias AlwaysThursday.Usuario.Usuario`: permite escribir `Usuario` en vez del nombre completo.
- `import Plug.Conn`: permite llamar las funciones de ese módulo sin el prefijo.

---

## 2. Tipos de datos

| Escritura | Qué es | Ejemplo del repo |
|---|---|---|
| `:ok`, `:error`, `:noproc` | **átomo**: una constante cuyo valor es su nombre | `{:ok, usuario_id}` |
| `"texto"` | string | `"es obligatorio"` |
| `10`, `-1` | entero | `vuelo_asiento_ventana: 10` |
| `nil` | "no hay valor" | `fecha_interes: nil` |
| `true`, `false` | booleanos | |
| `{a, b}` | **tupla**: tamaño fijo, se usa para agrupar | `{2026, 3}`, `{:ok, vuelo_id}` |
| `[a, b, c]` | **lista** | `[{patron, condiciones, resultado}]` |
| `%{clave: valor}` | **mapa** con claves átomo | `%{usuario_id: id, vuelos_coincidentes: []}` |
| `%{"clave" => valor}` | **mapa** con claves string | los parámetros que llegan del JSON |
| `~D[2026-03-15]` | fecha (`%Date{}`) | tests |
| `~T[10:00:00]` | hora (`%Time{}`) | tests |

### Convención `{:ok, valor}` / `{:error, motivo}`
Muchas funciones devuelven una tupla que dice si salió bien: `{:ok, vuelo_id}` o
`{:error, :no_encontrado}`. Después se mira con `case` cuál de las dos vino.

### Mapas
```elixir
estado.usuario_id                          # leer una clave átomo (falla si no existe)
Map.get(parametros, "fecha_interes")       # leer cualquier clave (nil si no existe)
Map.fetch(parametros, "vuelo_nombre")      # {:ok, valor} o :error si no existe
Map.put(errores, "vuelo_nombre", "...")    # devuelve un mapa NUEVO con la clave agregada
%{estado | vuelos_coincidentes: nuevos}    # devuelve un mapa NUEVO con una clave existente cambiada
map_size(errores)                          # cantidad de claves
Map.fetch!(pedido_asientos, :ventana)      # el valor, o falla si la clave no existe
Map.has_key?(estado.reservas, usuario_id)  # true o false
Map.take(estado, [:vuelo_id, :vuelo_nombre]) # mapa NUEVO solo con esas claves
Map.delete(estado, :reservas)              # mapa NUEVO sin esa clave
Map.update!(disponibles, :ventana, fn cantidad -> cantidad - 1 end) # cambia una clave con una función
```

`Map.new(lista, fn elemento -> {clave, valor} end)` arma un mapa a partir de una lista: la función
devuelve el par de cada elemento. En `Vuelo.asignar_asientos/2`:

```elixir
Map.new(@tipos_de_asiento, fn tipo ->
  {tipo, Map.fetch!(asientos_disponibles, tipo) - Map.fetch!(pedido_asientos, tipo)}
end)
```

**Los datos son inmutables**: `Map.put` no modifica `errores`, devuelve otro mapa. Por eso se escribe
`errores = Map.put(errores, …)`, que guarda el resultado en una variable nueva con el mismo nombre.

### Listas: `[cabeza | cola]`
```elixir
[datos_vuelo | estado.vuelos_coincidentes]   # lista nueva: datos_vuelo adelante, el resto atrás
[un_interes | _resto] = lista                 # toma el primer elemento (pattern matching)
```

### Strings: interpolación `#{}` y concatenación `<>`
```elixir
"#{anio}-#{mes_con_dos_digitos}"     # mete valores dentro de un string -> "2026-03"
valor <> "-01"                       # concatena dos strings -> "2026-03-01"
```

---

## 3. Pattern matching (lo más importante de Elixir)

En Elixir, `=` **no es asignación**: es "hacé coincidir la forma de la izquierda con el valor de la
derecha". Si la izquierda tiene variables, se llenan con las partes que correspondan. Si la forma no
coincide, el programa falla (`MatchError`).

```elixir
{:ok, vuelo_id} = AlwaysThursday.crear_vuelo(datos)
# si devolvió {:ok, "0192..."} -> vuelo_id = "0192..."
# si devolvió {:error, motivo}  -> crash (lo usamos a propósito: let it crash)
```

Se usa también en los parámetros de las funciones:

```elixir
def obtener(conn, %{"vuelo_id" => vuelo_id}) do
# el segundo parámetro tiene que ser un mapa con la clave "vuelo_id"; su valor queda en vuelo_id
```

### `_` y `_nombre`: ignorar
`_` coincide con cualquier cosa y no guarda nada. `_motivo` es lo mismo, pero con nombre para que se
entienda qué se ignora (y el compilador no avisa "variable sin usar").

```elixir
{:ok, _pid_vuelo} -> {:ok, vuelo_id}
```

### `^`: pin
Normalmente una variable a la izquierda de un match se **vuelve a llenar**. Con `^` se usa su valor
actual y se exige que coincida.

```elixir
assert_receive {:DOWN, ^referencia_monitor, :process, _pid, _motivo}
# espera un mensaje :DOWN cuya referencia sea EXACTAMENTE referencia_monitor
```

---

## 4. Control de flujo

### `case`
Compara un valor contra varios patrones, en orden, y ejecuta el primero que coincide.

```elixir
case Registry.lookup(AlwaysThursday.InteresVueloRegistry, interes_vuelo_id) do
  [{pid, _datos_registrados}] -> pid      # lista con un elemento
  [] -> nil                               # lista vacía
end
```

### `when`: guardas
Agrega una condición extra a un patrón.

```elixir
case Map.fetch(parametros, nombre_campo) do
  {:ok, valor} when is_binary(valor) -> ...   # vino y es un string
  {:ok, _valor_que_no_es_texto} -> ...        # vino pero no es string
  :error -> ...                               # no vino
end
```

### `cond`
Como un `if / else if / else`: evalúa condiciones en orden y usa la primera verdadera. `true ->` es
el "si no".

```elixir
cond do
  valor == nil -> {nil, errores}
  is_binary(valor) -> ...
  true -> {nil, Map.put(errores, nombre_campo, mensaje_formato)}
end
```

### `if … else … end`
Devuelve un valor, como todo en Elixir:

```elixir
destino_del_vuelo =
  if destino == nil do
    contexto.destino
  else
    destino
  end
```

`and`, `or`, `not`, `==`, `!=` son los operadores lógicos y de comparación.

---

## 5. Funciones anónimas

### `fn parametros -> cuerpo end`
Una función sin nombre, que se puede guardar en una variable o pasar a otra función.

```elixir
Enum.map(vuelos, fn vuelo ->
  vuelo_a_json(vuelo)
end)
```

### Llamarla: `funcion.()`
Las funciones anónimas se llaman con un **punto** antes del paréntesis:

```elixir
condicion.()     # ejecuta la función guardada en `condicion`
```

### Funciones de `Enum` que usamos
- `Enum.map(lista, fn x -> ... end)`: lista nueva con la función aplicada a cada elemento.
- `Enum.find(lista, fn x -> ... end)`: el primer elemento para el que la función da `true` (o `nil`).
- `Enum.reduce(lista, inicial, fn elemento, acumulado -> ... end)`: recorre la lista llevando un
  valor acumulado. En `InteresVuelo` el acumulado es el estado, que se va actualizando vuelo a vuelo.
- `Enum.sort(lista)`: ordena.
- `Enum.join(lista, "\n")`: un solo string, con ese separador entre elementos. En `Usuario` arma el cuerpo de los mails.
- `Enum.filter(lista, fn x -> ... end)`: lista nueva solo con los elementos para los que la función da `true`.
- `Enum.random(lista)`: un elemento al azar. En `Vuelo` elige el tipo de asiento para "cualquiera".
- `Enum.each(lista_o_mapa, fn x -> ... end)`: hace algo con cada elemento y no arma nada nuevo
  (devuelve `:ok`). Con un mapa, cada elemento es un par `{clave, valor}`.
- `length(lista)`: cantidad de elementos.
- `Enum.count(lista, fn x -> ... end)`: cuántos elementos dan `true`. En `MonitorDeCarga` cuenta los
  pids que corren en este nodo: `Enum.count(pids, fn pid -> node(pid) == node() end)`.

### Variables de entorno: `System.get_env/1`, `System.put_env/1` y `Dotenvy.source!/1`
`System.get_env("NOMBRE")` devuelve el valor de esa variable de entorno, o `nil` si no está.
`System.put_env(nombre, valor)` la define. `Dotenvy.source!([".env"])` (librería `dotenvy`) lee el
archivo `.env` y devuelve sus variables en un mapa `%{"NOMBRE" => "valor"}`; si el archivo no existe,
devuelve un mapa vacío. `Enum.each(mapa, fn {clave, valor} -> ... end)` recorre el mapa de a un par
para hacer algo con cada uno (no arma una lista nueva, a diferencia de `Enum.map`). En
`config/runtime.exs`:

```elixir
variables_del_archivo = Dotenvy.source!([".env"])

Enum.each(variables_del_archivo, fn {nombre_variable, valor_variable} ->
  if System.get_env(nombre_variable) == nil do
    System.put_env(nombre_variable, valor_variable)
  end
end)
```

### Opciones de TLS para el SMTP (`config/runtime.exs`)
Son opciones de `:ssl`, el módulo de Erlang que hace TLS. `gen_smtp` no las arma solo y OTP valida
el certificado por defecto, así que hay que pasárselas:

```elixir
opciones_tls = [
  verify: :verify_peer,                              # validar el certificado del servidor
  cacerts: :public_key.cacerts_get(),                # contra los certificados raíz del sistema operativo
  server_name_indication: String.to_charlist(relay), # el nombre del servidor al que nos conectamos
  depth: 99,                                         # cuántos certificados intermedios se aceptan
  customize_hostname_check: [
    match_fun: :public_key.pkix_verify_hostname_match_fun(:https) # compara el nombre del relay con el certificado
  ]
]
```

`String.to_charlist/1` pasa un string de Elixir (`"smtp.resend.com"`) a la lista de caracteres que
esperan muchas funciones de Erlang (`~c"smtp.resend.com"`).

### Pegar listas: `++`
`lista1 ++ lista2` devuelve una lista nueva con los elementos de las dos, en ese orden.
En `config/runtime.exs` se le suman las opciones de cifrado (`tls` o `ssl`) a la config SMTP.

---

## 6. Cosas de OTP que aparecen como sintaxis

### Nombre `{:via, Registry, {registro, clave}}`
Es una tupla que le dice a `GenServer` "buscá el proceso en este `Registry` con esta clave". Con un
tercer elemento (`{registro, clave, valor}`), al registrar se guarda además un valor asociado.

```elixir
{:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}}
```

### Match specs: `:"$1"`, `:_`
`Registry.select/2` recibe una "especificación de búsqueda" heredada de Erlang:
`[{patron, condiciones, resultado}]`.

- `:"$1"`, `:"$2"`: variables (guardan esa parte de la entrada).
- `:_`: ignorar esa parte.
- Condiciones: tuplas tipo `{:==, a, b}`; `{:map_get, :usuario_id, :"$2"}` es "`$2.usuario_id`".

Está comentado paso a paso en `Usuario.handle_call(:obtener_intereses_vuelos, …)` y en
`InteresVuelo.handle_continue(:escanear, …)`.

### `:sys.get_state(pid)`, `:crypto`, …
Un módulo que empieza con `:` es un módulo de **Erlang** (`:sys`, `:crypto`). Se llaman igual que
los de Elixir.

### `Task.start_link(fn -> … end)`, `Process.sleep/1` y `exit/1`
`Task.start_link/1` arranca un proceso que corre esa función y queda linkeado a quien lo llamó.
Cuando la función termina, el proceso sale con `:normal`. `Process.sleep(60 * 1000)` frena ese
proceso 60 segundos. `exit(motivo)` lo termina en el momento con ese motivo: si el motivo no es
`:normal`, `:shutdown` ni `{:shutdown, _}`, un supervisor con `restart: :transient` lo vuelve a
levantar.

```elixir
Task.start_link(fn ->
  enviar(envio)
end)

Process.sleep(@espera_antes_de_reintentar_ms)
exit({:error_al_enviar, motivo})
```

### `use GenServer, restart: :transient`
Las opciones de `use GenServer` arman el child spec por defecto del módulo. `Vuelo` declara
`restart: :transient`: cuando cierra termina con `:normal` y el supervisor no lo vuelve a levantar;
si crashea, sí.

### `GenServer.cast` y `handle_cast`
`GenServer.cast(nombre, mensaje)` manda el mensaje y sigue, sin esperar respuesta (devuelve `:ok`
siempre, aunque el proceso no exista). Lo recibe `handle_cast(mensaje, estado)`, que devuelve
`{:noreply, nuevo_estado}`. El `Vuelo` le avisa así al `Usuario` la compra y la cancelación:

```elixir
GenServer.cast(
  nombre_del_proceso(usuario_id),
  {:notificar_compra_confirmada, datos_compra}
)
```

### `Process.send_after/3` y `handle_info`
`Process.send_after(self(), :fin_oferta, milisegundos)` programa un mensaje para el propio proceso.
Cuando vence el tiempo, el mensaje entra al mailbox como cualquier otro y lo atiende `handle_info`.
`max(a, b)` devuelve el mayor de los dos (acá, para no pasar un tiempo negativo).

```elixir
milisegundos_a_esperar = max(milisegundos_restantes, 0)
Process.send_after(self(), :fin_oferta, milisegundos_a_esperar)

def handle_info(:fin_oferta, estado) do ... end
```

### Terminar desde un callback: `{:stop, motivo, …}`
En vez de `{:reply, …}` o `{:noreply, …}`, un callback puede devolver `{:stop, :normal, estado}`
(en `handle_info`) o `{:stop, :normal, respuesta, estado}` (en `handle_call`: primero le responde a
quien llamó y después termina). Así cierra el `Vuelo`.

### Fechas y horas con zona: `DateTime`
`DateTime.utc_now()` es el momento actual en UTC. `DateTime.add(momento, 1800, :second)` le suma
tiempo, `DateTime.diff(fin, inicio, :millisecond)` da la diferencia en esa unidad y
`DateTime.to_iso8601(momento)` lo pasa a texto (`"2026-11-07T20:03:21.594000Z"`).

### Child spec: `%{id:, start:, restart:}`
El mapa que recibe `DynamicSupervisor.start_child/2`. `start` es `{módulo, función, argumentos}`:
en un restart el supervisor llama esa función con esos argumentos. `restart: :transient` lo
vuelve a levantar solo si terminó mal.

```elixir
%{
  id: EnvioMail,
  start: {EnvioMail, :start_link, [envio]},
  restart: :transient
}
```

Para una oferta, `envio` es la tupla `{:oferta, usuario_id, vuelo_id, fin_oferta, mail}`.
El patrón de `enviar/1` extrae esos datos para consultar el vuelo y confirmar el resultado al usuario.
Para compras y cancelaciones, `envio` es el propio `%Swoosh.Email{}`.

### `Agent`: un proceso que solo guarda un valor
> Ya no se usa: desde el 2026-11-22 las copias (`VueloRespaldo`, `UsuarioRespaldo`) son `GenServer`.
> Queda como referencia de la versión de un solo nodo.

`Agent` es un GenServer ya armado cuyo único trabajo es guardar un estado. Se le pasan funciones
anónimas que **corren dentro del Agent**: `Agent.start_link(fn -> valor_inicial end, name: …)`
lo crea, `Agent.get(agent, fn estado -> lo_que_devuelvo end)` lee (es un call) y
`Agent.cast(agent, fn estado_anterior -> estado_nuevo end)` lo reemplaza sin esperar (es un cast).
`use Agent, restart: :temporary` arma su child spec, igual que `use GenServer`. Así son los
respaldos (`VueloRespaldo`, `UsuarioRespaldo`):

```elixir
Agent.cast(
  {:via, Registry, {AlwaysThursday.VueloRespaldoRegistry, vuelo_id}},
  fn _estado_anterior -> estado_vuelo end
)
```

`restart: :temporary` significa que el supervisor nunca lo vuelve a levantar, termine como termine.

### `Process.monitor/1` y el mensaje `:DOWN`
> El ejemplo de abajo es de la versión de un solo nodo. Hoy el `:DOWN` aparece en las copias, para
> enterarse de que falló la tarea de "ponerse al día" (ver `async_nolink` más abajo).

`Process.monitor(pid)` hace que, cuando ese proceso termine (por lo que sea), al que monitorea le
llegue el mensaje `{:DOWN, referencia, :process, pid, motivo}`. A diferencia de un link, el que
monitorea no muere: solo se entera. El `Vuelo` monitorea a su respaldo y lo repone al recibirlo:

```elixir
def handle_info({:DOWN, _referencia_monitor, :process, _pid_respaldo, _motivo}, estado) do
  crear_respaldo(estado)
  {:noreply, estado}
end
```

### `try … rescue` y `try … catch :exit`
> Las copias ya no lo usan (sus `exit` se aíslan con `Task.Supervisor.async_stream_nolink`, ver más
> abajo). Hoy aparece en `MonitorDeCarga.obtener_resumen/1`: si el monitor de otro nodo no contesta,
> el `call` hace un exit y se lo convierte en `{:error, :no_disponible}`.

Casi siempre dejamos que el proceso crashee, pero cuando hay que esperar en vez de caerse se atrapa
el error. `rescue` atrapa excepciones lanzadas con `raise` (como el `ArgumentError` de
`Registry.lookup` cuando el Registry no existe); `catch :exit, motivo` atrapa los **exits**, como el
que hace un `GenServer.call` a un proceso que no está. El valor del `try` es el del bloque que haya
corrido:

```elixir
resultado =
  try do
    VueloRespaldoSupervisor.start_respaldo(estado.vuelo_id, estado)
  catch
    :exit, _motivo -> :supervisor_no_disponible
  end
```

### `DynamicSupervisor.terminate_child/2`
Termina a un hijo del supervisor (sin que lo vuelva a levantar) a partir de su pid. Devuelve `:ok`
o `{:error, :not_found}` si ese pid ya no es hijo suyo. Lo usa `VueloRespaldo.detener/1`.

### Distribución: `node()`, `node(pid)`, `Node.list()`
`node()` es el nombre del nodo actual (`:nodo1@nodo1`); `node(pid)` es el nodo donde vive ese
proceso; `Node.list()` son los otros nodos conectados. Un nombre de nodo es un átomo con `@`, por
eso en la config se escribe `:nodo1@nodo1` (o `:"nodo1@PC-masterRaceV2"` si tiene guiones).

```elixir
nodos_conectados = [node() | Node.list()]
```

### Mirar el cluster desde afuera: `Node.connect/1`, `Node.list(:hidden)` y `:rpc.call/4`
Lo usa el comando de inspección del `README.md`, que corre en un nodo **oculto** (`--hidden`): se
conecta a los nodos sin sumarse a la malla, así no lo cuenta libcluster ni Horde. `Node.connect(nodo)`
abre la conexión; desde un nodo oculto, los nodos conectados aparecen en `Node.list(:hidden)` (no en
`Node.list()`). `:rpc.call(nodo, Modulo, :funcion, [argumentos])` ejecuta la función **en ese nodo**
y devuelve el resultado.

```elixir
Node.connect(:nodo1@nodo1)
copias_locales = :rpc.call(:nodo1@nodo1, :pg, :get_local_members, [AlwaysThursday.GruposDeCopias, {:vuelo, vuelo_id}])
```

### Llamar a un proceso con nombre en otro nodo: `{nombre, nodo}`
Un proceso registrado con un nombre local se puede llamar desde otro nodo con la tupla
`{nombre, nodo}`. Así el `Vuelo` crea copias en cada nodo:

```elixir
DynamicSupervisor.start_child({__MODULE__, nodo}, {AlwaysThursday.VueloRespaldo, {vuelo_id, estado_vuelo}})
```

### `:net_kernel.monitor_nodes(true)`, `{:nodeup, nodo}` y `{:nodedown, nodo}`
Después de llamarla, el proceso recibe en `handle_info` un mensaje cada vez que se conecta o se
desconecta un nodo. La usan los sincronizadores (`VueloSincronizador`, `UsuarioSincronizador`).

### Grupos de procesos con `:pg`
`:pg` (de Erlang) mantiene grupos de procesos que se ven desde todos los nodos. Un **scope** es un
proceso que guarda los grupos (el nuestro es `AlwaysThursday.GruposDeCopias`); un grupo puede tener
cualquier nombre (el nuestro es `{:vuelo, vuelo_id}` o `{:usuario, usuario_id}`).

```elixir
:pg.join(AlwaysThursday.GruposDeCopias, {:vuelo, vuelo_id}, self())     # me sumo al grupo
:pg.get_members(AlwaysThursday.GruposDeCopias, {:vuelo, vuelo_id})       # pids de todos los nodos
:pg.get_local_members(AlwaysThursday.GruposDeCopias, {:vuelo, vuelo_id}) # solo los de este nodo
:pg.which_groups(AlwaysThursday.GruposDeCopias)                          # todos los grupos
```

Un proceso sale solo del grupo cuando termina. `:pg` no trae child spec de Elixir, así que el scope se
arranca con un mapa (`%{id: ..., start: {:pg, :start_link, [scope]}}`, ver `CopiasRootSupervisor`).

### Horde: `{:via, Horde.Registry, ...}`, `use Horde.DynamicSupervisor` y `Horde.Cluster`
Horde es el reemplazo distribuido de `Registry` y `DynamicSupervisor`, con la misma forma de uso:
`{:via, Horde.Registry, {AlwaysThursday.HordeVueloRegistry, vuelo_id}}` busca el proceso en todo el
cluster, y `Horde.DynamicSupervisor.start_child/2` elige en qué nodo arrancarlo.
`Horde.Cluster.members(modulo)` devuelve la lista de miembros (`[{modulo, nodo}, ...]`) y
`Horde.Cluster.set_members(modulo, miembros)` la cambia (lo usa `AlwaysThursday.dar_de_baja_nodo/1`).

### Tareas que no tiran abajo a quien las lanza: `Task.Supervisor.async_stream_nolink`
Corre la función para cada elemento de la lista, en paralelo, cada una en una tarea de un
`Task.Supervisor`. Las tareas **no están linkeadas** a quien llama: si una falla o se pasa del
`timeout`, vuelve como `{:exit, motivo}` en vez de matarlo. Si salió bien vuelve `{:ok, resultado}`.
Es perezosa: las tareas corren recién cuando se recorre el resultado (con `Enum`).

```elixir
resultados =
  Task.Supervisor.async_stream_nolink(
    AlwaysThursday.VueloTareasSupervisor,
    copias,
    fn pid_copia -> GenServer.call(pid_copia, {:guardar, estado_vuelo}, tiempo_maximo_ms) end,
    timeout: tiempo_maximo_ms,
    on_timeout: :kill_task,
    max_concurrency: max(length(copias), 1)
  )
```

`Task.Supervisor.async_nolink(supervisor, fn -> ... end)` lanza una sola tarea igual de aislada. Su
resultado llega como mensaje `{referencia, resultado}` a `handle_info`; con
`Process.demonitor(referencia, [:flush])` se descarta el `:DOWN` que llegaría después.

### Guardas: `when is_reference(x)`
Una guarda agrega una condición a la cabeza de una función. `is_reference/1` es verdadero si el valor
es una referencia (como la que identifica a una tarea):

```elixir
def handle_info({referencia_tarea, estados_leidos}, estado_copia) when is_reference(referencia_tarea) do
```

### `GenServer.call(nombre, mensaje, timeout)` y `GenServer.stop/3`
El tercer argumento de `call` es cuánto esperar (en ms) antes de hacer `exit` (el default es 5000).
`GenServer.stop(pid, :normal, timeout)` termina un proceso desde afuera.

### `init` que no arranca: `:ignore` y `{:stop, motivo}`
`init` puede devolver `:ignore` (el proceso no arranca y el supervisor lo da por bueno) o
`{:stop, motivo}` (no arranca y `start_link` devuelve `{:error, motivo}`). El `Vuelo` devuelve
`{:stop, :no_disponible}` si al crearse no juntó mayoría.

### Responder y seguir: `{:reply, respuesta, estado, {:continue, algo}}`
Un `handle_call` puede contestar y, antes de atender otro mensaje, ejecutar `handle_continue(algo, …)`.
El `Vuelo` lo usa para contestarle al último comprador y después escribir la lápida.

### Comparar tuplas
Erlang compara tuplas elemento por elemento, de izquierda a derecha (y los átomos, alfabéticamente).
Por eso la versión `{época, nodo, contador}` se compara directamente con `>`:
`{2, :nodo1@nodo1, 0} > {1, :nodo3@nodo3, 9}` es `true`.

### Más funciones de `Enum` y aritmética
- `Enum.flat_map(lista, fn x -> [..] end)`: como `map`, pero cada función devuelve una lista y se
  juntan todas (devolver `[]` es "saltear ese elemento").
- `Enum.uniq(lista)`: saca repetidos. `Enum.reject(lista, fn x -> condicion end)`: saca los que cumplen.
- `Enum.max_by(lista, fn x -> clave end)`: el elemento con la clave más grande.
- `div(a, b)`: división entera (`div(3, 2)` es `1`).

### Expresiones regulares: `~r/.../` y `Regex.run`
`~r/(\d+)$/` es una expresión regular (acá: "dígitos al final"). `Regex.run(regex, texto)` devuelve
`[coincidencia_completa, grupo1, ...]` o `nil`. Lo usa `config/runtime.exs` para sacar el número del
nombre del nodo y calcular el puerto.

### Logs: `require Logger`, `Logger.info` y `Logger.warning`
`Logger` es el módulo de logs de Elixir. Sus funciones son **macros**, por eso hay que poner
`require Logger` al principio del módulo antes de usarlas. El nivel (`info`, `warning`, `error`) indica
la importancia de la línea. Lo usa `MonitorDeCarga` cada 5 s:

```elixir
Logger.warning("Pico de carga en #{node()}: #{texto_resumen}")
```

### Eventos de `:telemetry`: `:telemetry.attach/4`, `:telemetry.detach/1` y `Function.capture/3`
`:telemetry` es una librería de Erlang para avisar "pasó tal cosa" (un **evento**, una lista de
átomos como `[:phoenix, :endpoint, :stop]`) a quien se haya anotado. `:telemetry.attach(id, evento,
funcion, configuracion)` anota una función (**handler**) que se llama en cada evento, **en el proceso
que emite el evento** (acá, el proceso del request). Si el handler falla, `:telemetry` lo desengancha
y no lo vuelve a llamar. `:telemetry.detach(id)` lo saca a mano.

`Function.capture(Modulo, :funcion, aridad)` devuelve una referencia a una función pública de un
módulo, para pasarla como valor (lo mismo que `&Modulo.funcion/aridad`, sin usar `&`):

```elixir
funcion_handler = Function.capture(__MODULE__, :manejar_fin_de_request, 4)
:ok = :telemetry.attach(@id_handler_telemetry, @evento_fin_de_request, funcion_handler, nil)
```

### Medir tiempo y la VM: `System.monotonic_time/1`, `System.convert_time_unit/3`, `:erlang.system_info/1`, `:erlang.statistics/1`
- `System.monotonic_time(:millisecond)`: un reloj que **nunca va para atrás** (no le afectan los
  cambios de hora). Su valor solo sirve para restar dos mediciones y obtener un intervalo.
- `System.convert_time_unit(valor, :native, :microsecond)`: pasa un tiempo de la unidad interna de la
  VM (`:native`, la que usa `:telemetry` para la duración) a microsegundos.
- `:erlang.system_info(:process_count)`: cuántos procesos hay vivos en el nodo.
- `:erlang.statistics(:run_queue)`: cuántos procesos están listos para correr esperando un
  scheduler. Si crece y se mantiene alto, la VM no da abasto.
- `Float.round(numero, 2)`: redondea a 2 decimales. `/` siempre devuelve un float (`3 / 2` es `1.5`).
- `Atom.to_string(:nodo1@nodo1)`: `"nodo1@nodo1"` (lo usa `MonitoreoController` para el JSON).

---

### Scripts sueltos: `Mix.install`, `__DIR__`, `System.cmd` y `System.halt`

Lo usa `scripts/pruebas_cluster.exs`, un archivo `.exs` que se corre con `elixir archivo.exs`, fuera
del proyecto.

- `Mix.install([{:req, "~> 0.5"}])`: descarga y carga dependencias solo para ese script, sin tocar
  `mix.exs`. La primera vez necesita internet; después queda en caché.
- `Req.request(method: :post, url: "...", json: mapa, retry: false)`: un pedido HTTP. Devuelve
  `{:ok, respuesta}` (con `respuesta.status` y `respuesta.body`, que ya viene decodificado si es
  JSON) o `{:error, excepcion}`. `Exception.message(excepcion)` da el texto del error.
- `__DIR__`: la carpeta del archivo que se está corriendo. `Path.expand("..", __DIR__)` es la
  carpeta de arriba (la raíz del repo).
- `System.cmd("docker", ["compose", "kill", "nodo1"], cd: carpeta, stderr_to_stdout: true)`: corre
  un programa del sistema y devuelve `{salida, codigo_de_salida}`.
- `System.halt(1)`: termina el programa con ese código de salida (distinto de 0 = algo falló).
- `IO.puts(texto)`: imprime una línea. `inspect(valor)`: cualquier valor como texto, para mostrarlo.

### Correr en paralelo: `Task.async_stream`

```elixir
resultados = Task.async_stream(elementos, funcion, max_concurrency: 20, timeout: 60_000)
Enum.map(resultados, fn {:ok, resultado} -> resultado end)
```

Corre `funcion` para cada elemento, cada una en su propio proceso, con hasta `max_concurrency` a
la vez, y entrega los resultados en el mismo orden que los elementos (cada uno como
`{:ok, resultado}`). En el script se usa para que 100 usuarios compren al mismo tiempo. A diferencia
de `Task.Supervisor.async_stream_nolink`, las tareas quedan linkeadas a quien las lanza: si una
falla, falla el script (que es lo que queremos en una prueba).

### Rangos y más funciones de listas, mapas y keywords
- `1..100`: un rango. `Enum.to_list(1..100)` lo convierte en la lista `[1, 2, ..., 100]`.
- `Enum.zip(lista_a, lista_b)`: une las dos listas de a pares: `[{a1, b1}, {a2, b2}, ...]`.
- `Enum.concat(lista_de_listas)`: una sola lista con todos los elementos.
- `Enum.frequencies_by(lista, fn x -> clave end)`: cuántos elementos hay por clave, por ejemplo
  `%{201 => 10, 409 => 90}`.
- `Enum.at(lista, posicion)`: el elemento en esa posición (empieza en 0).
- `List.delete(lista, elemento)`: la lista sin ese elemento. `List.first(lista)`: el primero.
- `Keyword.put(opciones, :json, cuerpo)`: agrega (o reemplaza) una opción en una lista de opciones
  `[clave: valor]`.
- `rem(a, b)`: resto de la división entera (`rem(7, 3)` es `1`). En el script reparte los pedidos
  entre los tres nodos.

## 7. Phoenix: Router y Endpoint

`router.ex` y `endpoint.ex` usan **macros**: palabras que parecen funciones pero que, al compilar,
generan código.

```elixir
pipeline :api do
  plug :accepts, ["json"]            # todo request de este pipeline solo acepta JSON
end

scope "/api", AlwaysThursdayWeb do   # rutas que empiezan con /api; los controladores son AlwaysThursdayWeb.*
  pipe_through :api                  # pasan por el pipeline :api
  post "/vuelos", VueloController, :crear          # POST /api/vuelos -> VueloController.crear/2
  get "/vuelos/:vuelo_id", VueloController, :obtener
  # :vuelo_id es un parámetro de la URL; llega en el mapa como "vuelo_id"
end
```

`plug Algo` en el Endpoint agrega un paso por el que pasa cada request, en orden.

Cada acción de un controlador recibe `conn` (la conexión: request + respuesta que se va armando) y
`parametros` (un mapa con lo que vino en la URL y en el JSON, con **claves string**).

```elixir
conn_con_estado = put_status(conn, 201)   # devuelve una conn nueva con el código 201
json(conn_con_estado, %{usuario_id: id})  # la convierte a JSON y la envía
```

---

## 8. Tests (ExUnit)

```elixir
setup do
  ...
  %{usuario_id: usuario_id, ...}     # lo que devuelve setup llega a cada test como `contexto`
end

test "descripción", contexto do
  assert valor == esperado                  # falla si no es verdadero
  assert {:ok, id} = funcion()              # falla si no coincide el patrón (y llena `id`)
  assert_receive {:DOWN, ...}               # espera que llegue ese mensaje al proceso del test
  refute_received {:email, ...}             # falla si ese mensaje YA está en el mailbox (no espera)
  flunk("mensaje")                          # hace fallar el test a propósito
end
```

Un patrón puede tener otro patrón adentro y además guardar el todo con `= variable`. En
`EnvioMailTest` se espera solo el mail cuyo destinatario es el de ese test, y se lo guarda en `mail`:

```elixir
mail_usuario = contexto.mail_usuario
assert_receive {:email, %{to: [{"", ^mail_usuario}]} = mail}, 1000
```

Tests de la API (`Phoenix.ConnTest`):

```elixir
respuesta = post(build_conn(), "/api/vuelos", datos)   # simula un POST con ese cuerpo
cuerpo = json_response(respuesta, 201)                 # exige código 201 y decodifica el JSON
```

En `EnvioMailTest`, `ProveedorControlado` usa `receive do ... after 5_000 -> ... end` para
esperar el mensaje `:aceptar_correo` hasta cinco segundos. `on_exit(fn -> ... end)` repone la
configuración de Swoosh al terminar el test. `refute_receive {:intento_smtp, _, _}, 150`
observa el buzón durante 150 ms para detectar un segundo intento.

La prueba de falta de quórum usa `:erlang.trace(usuario, true, [:send])` para observar la
respuesta de error del usuario antes de devolver la copia a su grupo. El bloque `after` de
`try` ejecuta esa limpieza incluso si falla una aserción. En `EnvioMail.vigencia_de_oferta/2`,
un `catch` antes del `end` de la función captura la salida si el vuelo cae durante la consulta.
La guarda `when resultado in [:aceptado, :oferta_cerrada]` de `finalizar_aviso_oferta/3`
admite esos dos resultados. `DateTime.compare/2` devuelve `:lt` cuando el primer instante
es anterior al segundo.

---

## 9. Lo que evitamos (para reconocerlo en internet)

### Pipe `|>`
Pasa el resultado de la izquierda como **primer parámetro** de la función de la derecha.

```elixir
lista |> Enum.map(f) |> Enum.sort()
# es lo mismo que:
lista_transformada = Enum.map(lista, f)
Enum.sort(lista_transformada)
```

### `with … <- … do … else … end`
Encadena varios pattern matchings. Si todos coinciden, ejecuta el `do`. Si alguno no coincide,
salta al `else`. Equivale a varios `case` anidados.

```elixir
with {:ok, a} <- paso_uno(),
     {:ok, b} <- paso_dos(a) do
  {:ok, b}
else
  _ -> :error
end
```

### Captura `&`
Forma corta de escribir una función anónima. `&1` es el primer parámetro.

```elixir
Enum.map(vuelos, &(&1.vuelo_id))       # = Enum.map(vuelos, fn vuelo -> vuelo.vuelo_id end)
Enum.reduce(vuelos, estado, &procesar/2)  # = fn vuelo, estado -> procesar(vuelo, estado) end
```

### Alias múltiple
```elixir
alias AlwaysThursday.Usuario.{Usuario, UsuarioSupervisor}
# = dos líneas: alias AlwaysThursday.Usuario.Usuario / alias AlwaysThursday.Usuario.UsuarioSupervisor
```
