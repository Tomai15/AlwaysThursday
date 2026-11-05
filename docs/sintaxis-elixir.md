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
  requests.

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
- `Enum.join(lista, "\n")`: un solo string, con ese separador entre elementos. En `EnvioMail` arma el cuerpo del mail.
- `length(lista)`: cantidad de elementos.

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
  enviar(datos_envio)
end)

Process.sleep(@espera_antes_de_reintentar_ms)
exit({:error_al_enviar, motivo})
```

### Child spec: `%{id:, start:, restart:}`
El mapa que recibe `DynamicSupervisor.start_child/2`. `start` es `{módulo, función, argumentos}`:
en un restart el supervisor llama esa función con esos argumentos. `restart: :transient` lo
vuelve a levantar solo si terminó mal.

```elixir
%{
  id: EnvioMail,
  start: {EnvioMail, :start_link, [datos_envio]},
  restart: :transient
}
```

---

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
  flunk("mensaje")                          # hace fallar el test a propósito
end
```

Tests de la API (`Phoenix.ConnTest`):

```elixir
respuesta = post(build_conn(), "/api/vuelos", datos)   # simula un POST con ese cuerpo
cuerpo = json_response(respuesta, 201)                 # exige código 201 y decodifica el JSON
```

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
