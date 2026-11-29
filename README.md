# AlwaysThursday

Trabajo práctico de la materia **Arquitecturas Concurrentes**, en Elixir/OTP.

## Uso de IA

Se puede usar IA (Claude, Codex, etc.) para escribir código, con una regla central:
**todas las decisiones las toma un humano**. La IA tiene que consultar cada decisión, explicar las opciones
con sus pros y contras sin recomendar ninguna, y esperar la respuesta antes de implementar.

- Reglas completas: [`AGENTS.md`](AGENTS.md). Codex lo lee automáticamente, y Claude Code lo lee a través de `CLAUDE.md`.
- Arquitectura y decisiones (qué priorizamos y por qué, componentes, comunicación y diagramas):
  [`docs/arquitectura.md`](docs/arquitectura.md).

## Desarrollo

```sh
mix deps.get
mix test
mix format
```

## Cómo ejecutar el proyecto

Todo corre en Docker: tres nodos Elixir (`nodo1..3`), un balanceador nginx y el front.

### Requisitos

- **Docker Desktop** abierto (tiene que decir que está corriendo antes de usar `docker compose`).
- Un archivo **`.env`** en la raíz con los datos del mail: copiar `.env.example` y completarlo. Sin
  él, `docker compose` no arranca. Los mails salen por **Resend** (SMTP): en `SMTP_PASSWORD` va la
  clave de API de Resend y en `SMTP_FROM` un remitente del dominio verificado. Los tres nodos usan
  la misma cuenta. Los tests usan un adaptador simulado.

> **Ojo con los mails:** con datos reales, los mails salen de verdad (compra confirmada, vuelo
> coincidente, reserva vencida). Para probar sin mandar nada, poné en el `.env`
> `SMTP_RELAY=smtp.invalido.example`: el sistema funciona igual y el envío falla en silencio.

### Levantar y apagar

Desde la raíz del repo:

```sh
docker compose up --build    # levanta todo; la primera vez tarda varios minutos
docker compose down          # apaga todo (o Ctrl+C en la terminal del up y después down)
```

Después de cambiar código **Elixir** hay que reconstruir (`docker compose up --build`). Los cambios
en el **front** se ven solos: `frontend/` está montado en el contenedor y la página se recarga.

### Dónde entrar

| Qué | Dirección |
|---|---|
| Front (React + Vite) | http://localhost:5173 |
| API a través del balanceador (round-robin entre los 3 nodos) | http://localhost:4000/api/... |
| Monitoreo de carga de los 3 nodos | http://localhost:4000/api/monitoreo |
| Un nodo puntual | http://localhost:4001 (nodo1), 4002 (nodo2), 4003 (nodo3) |

El front usa el proxy de Vite: manda `/api` al balanceador (`URL_BALANCEADOR`). También se puede
correr fuera de Docker con `npm install` y `npm run dev` en `frontend/` (va a `localhost:4000`).

### Comandos útiles

```sh
docker compose logs -f nodo2         # logs de un nodo (el monitor reporta la carga cada 5 s)
docker compose logs -f front         # logs del front
docker compose kill nodo1            # se cae un nodo de golpe
docker compose start nodo1           # vuelve
```

## Pruebas de distribución

Todas se corrieron el **2026-11-24** con los 3 nodos en Docker. Al lado de cada una está lo que se
observó. Los comandos son para **Git Bash** (en PowerShell 5.1, `curl` es otro comando).

### Preparación: crear datos de prueba

```sh
# Un usuario
curl -s -X POST localhost:4000/api/usuarios -H 'Content-Type: application/json' \
  -d '{"mail_usuario":"prueba@example.com"}'
# -> {"usuario_id":"..."}       guardarlo:
USUARIO_ID=...

# Un vuelo (las horas van con segundos)
curl -s -X POST localhost:4000/api/vuelos -H 'Content-Type: application/json' -d '{
  "vuelo_nombre":"AT100", "vuelo_avion":"A320", "vuelo_origen":"EZE", "vuelo_destino":"COR",
  "vuelo_fecha_salida":"2026-12-10", "vuelo_fecha_llegada":"2026-12-10",
  "vuelo_hora_salida":"10:00:00", "vuelo_hora_llegada":"11:30:00",
  "vuelo_asiento_ventana":2, "vuelo_asiento_pasillo":2, "vuelo_asiento_centro":2,
  "vuelo_tiempo_oferta_minutos":120}'
# -> {..., "vuelo_id":"..."}    guardarlo:
VUELO_ID=...

# Una reserva
curl -s -w ' [%{http_code}]\n' -X POST localhost:4000/api/vuelos/$VUELO_ID/reservas \
  -H 'Content-Type: application/json' -d "{\"usuario_id\":\"$USUARIO_ID\"}"
# -> 201. Si se repite: 409 "ya tenés una reserva en este vuelo". Ese 409 es la forma de comprobar
#    más adelante que la reserva sobrevivió a una caída.
```

### Ver el cluster por dentro

Muestra los nodos vivos, en qué nodo corre el vuelo y cuántas copias tiene en cada nodo. Se corre
desde un nodo **oculto** dentro de un contenedor vivo, así no altera el cluster (si `nodo2` está
caído, usar otro contenedor):

```sh
docker compose exec -T -e VUELO_ID=$VUELO_ID nodo2 \
  elixir --sname inspector --hidden --cookie always_thursday_cookie -e '
vuelo_id = System.get_env("VUELO_ID")
nodos = [:nodo1@nodo1, :nodo2@nodo2, :nodo3@nodo3]
Enum.each(nodos, fn nodo -> Node.connect(nodo) end)
nodos_vivos = Node.list(:hidden)
IO.puts("nodos vivos: #{inspect(nodos_vivos)}")
[nodo_para_consultar | _resto] = nodos_vivos
case :rpc.call(nodo_para_consultar, Horde.Registry, :lookup, [AlwaysThursday.HordeVueloRegistry, vuelo_id]) do
  [{pid_del_vuelo, _valor}] -> IO.puts("el vuelo corre en: #{node(pid_del_vuelo)}")
  respuesta -> IO.puts("el vuelo no está en el registry: #{inspect(respuesta)}")
end
Enum.each(nodos_vivos, fn nodo ->
  copias_locales = :rpc.call(nodo, :pg, :get_local_members, [AlwaysThursday.GruposDeCopias, {:vuelo, vuelo_id}])
  IO.puts("copias del vuelo en #{nodo}: #{length(copias_locales)}")
end)'
```

Para un usuario: cambiar `HordeVueloRegistry` por `HordeUsuarioRegistry` y `{:vuelo, …}` por
`{:usuario, …}`.

### 1. El cluster se forma y el monitoreo ve los 3 nodos

```sh
curl -s localhost:4000/api/monitoreo
curl -s localhost:5173/api/monitoreo     # lo mismo, pasando por el front
```

**Se espera:** los tres nodos con sus métricas. **Observado:** OK, también a través del proxy del
front.

### 2. Cada vuelo y usuario tiene una copia en cada nodo

Crear los datos de la preparación y correr el comando de inspección.

**Se espera:** `copias del vuelo en …: 1` para los tres nodos. **Observado:** OK, para el vuelo y
para el usuario (el vuelo corría en nodo1 y el usuario en nodo3).

### 3. Se cae el nodo donde corre el vuelo

```sh
docker compose kill nodo1            # el nodo que mostró la inspección
curl -s -w ' [%{http_code}]\n' localhost:4000/api/vuelos/$VUELO_ID
# reservar otra vez con el mismo usuario (comando de la preparación)
```

**Se espera:** Horde relanza el vuelo en otro nodo, que se restaura desde las copias: el `GET` da
200 y la reserva repetida da **409** (la reserva no se perdió). **Observado:** OK, relanzado en nodo2
en ~10 s. El **primer** pedido después del `kill` tardó 10 s y devolvió **502** de nginx (todavía le
mandaba pedidos al nodo muerto); el siguiente ya dio 200.

### 4. El nodo vuelve

```sh
docker compose start nodo1
# esperar ~20 s y correr la inspección
```

**Se espera:** el sincronizador recrea las copias en nodo1 y, por la redistribución `:active`, Horde
le devuelve el vuelo. La reserva repetida sigue dando 409. **Observado:** OK.

### 5. Aviso de interés entre nodos y caída del nodo del interés

```sh
curl -s -X POST localhost:4000/api/usuarios/$USUARIO_ID/intereses -H 'Content-Type: application/json' \
  -d '{"lugar_origen":"EZE","lugar_destino":"MDZ","mes_interes":"2026-12"}'
# crear un vuelo EZE -> MDZ en diciembre (como en la preparación, cambiando destino y fecha)
curl -s localhost:4000/api/usuarios/$USUARIO_ID/vuelos_coincidentes
# matar el nodo donde vive el interés (o el del usuario) y volver a consultar
```

**Se espera:** el vuelo nuevo aparece en los coincidentes del usuario. Si se cae el nodo del
interés, Horde lo relanza sin su lista de vuelos ya notificados y vuelve a avisar. **Observado:** el
aviso llegó; después de matar el nodo, el mismo vuelo aparece **dos veces** en los coincidentes (y el
mail se manda dos veces). Es el comportamiento aceptado; está entre las dudas para los profes.

### 6. Sin mayoría: un solo nodo vivo

```sh
docker compose kill nodo2 nodo3
curl -s -w ' [%{http_code}]\n' -X POST localhost:4001/api/usuarios -H 'Content-Type: application/json' \
  -d '{"mail_usuario":"otro@example.com"}'
curl -s -w ' [%{http_code}]\n' localhost:4001/api/vuelos/$VUELO_ID
curl -s localhost:4001/api/monitoreo
docker compose start nodo2 nodo3
```

**Se espera:** toda escritura da **503** (no hay mayoría de copias). **Observado:** crear da 503 y el
monitoreo marca a nodo2 y nodo3 como `no_disponible`. **Leer** el vuelo da **200**: las lecturas no
piden quórum, así que en la minoría se puede leer un dato viejo.

### 7. Partición de red: un nodo vivo pero aislado

A diferencia de `kill`, el nodo sigue corriendo y atendiendo, pero no ve a los otros. Desde afuera no
se llega a su puerto, así que a la minoría se le pega desde adentro del contenedor:

```sh
docker network disconnect alwaysthursday_default alwaysthursday-nodo1-1     # aislar nodo1

# Minoría (nodo1): una escritura sobre un vuelo y un usuario que viven en nodo1
docker compose exec -T nodo1 curl -s -w ' [%{http_code}]\n' -X POST \
  localhost:4001/api/vuelos/$VUELO_ID/reservas -H 'Content-Type: application/json' \
  -d "{\"usuario_id\":\"$USUARIO_ID\"}"

# Mayoría (nodo2 y nodo3)
curl -s -w ' [%{http_code}]\n' localhost:4002/api/vuelos/$VUELO_ID

docker network connect alwaysthursday_default alwaysthursday-nodo1-1        # curar la partición
```

**Se espera:** la minoría rechaza las escrituras con 503 (quórum propio) aunque sus procesos sigan
vivos; la mayoría relanza los vuelos y usuarios de nodo1, los restaura y sigue atendiendo; al curar
queda un solo proceso por vuelo, con el estado de la mayoría. **Observado:**
- Minoría: escribir da **503** enseguida, antes y después de que se detecte la partición. Crear un
  usuario también da 503.
- Mayoría: tarda **~65 s** en detectar que nodo1 no responde (es el `net_ticktime` de Erlang, 60 s
  por defecto); hasta entonces los pedidos a procesos de nodo1 quedan colgados. Después relanza y
  restaura: una reserva nueva en la mayoría dio 201.
- Al curar: queda un solo proceso por vuelo, con la reserva hecha en la mayoría (409 desde los tres
  nodos).

### ⚠ Problema encontrado: vuelos que pasaron por una partición se pierden en la caída siguiente

Si después de curar la partición el nodo **se vuelve a caer** (otra partición o un `kill`), los
vuelos que vivían en él desde antes de la primera partición **no se relanzan**: dan **404** para
siempre, aun después de que el nodo vuelva, aunque sus copias (con las reservas) siguen en los otros
nodos. Los procesos creados después de la partición no tienen el problema (un vuelo nuevo en nodo1,
con `kill nodo1`, se relanzó al instante).

Lo que se vio con la inspección: el supervisor de Horde de la mayoría se queda con **0 hijos** de
vuelo (no tiene nada que relanzar) y el `HordeVueloRegistry` sigue apuntando a los pids muertos de
nodo1. Para reproducirlo: prueba 7 completa (aislar y curar) y después `docker compose kill nodo1`.
Causa: una combinación de comportamientos de Horde 0.10.0 ante la partición (la minoría relanza
procesos por una carrera al detectar las caídas, no apaga los suyos, y al curar el perdedor de cada
conflicto de nombres se reinicia fuera del control del supervisor distribuido). Se decidió aceptarlo
como limitación conocida (ver "Limitaciones conocidas" en
[`docs/arquitectura.md`](docs/arquitectura.md)).
