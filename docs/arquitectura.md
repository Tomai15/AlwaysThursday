# Arquitectura y decisiones

Sistema de reservas de vuelos para *Levantar vuelo*, hecho en Elixir/OTP. Este documento cuenta
**qué decidimos y por qué** y después describe la **arquitectura**: los componentes, cómo se
comunican, dónde vive el estado y qué pasa cuando algo falla.

## En una frase

Cada vuelo y cada usuario es **un proceso** (un actor) que vive en algún nodo del cluster. Ese
proceso es el único que decide sobre sus datos. Antes de confirmar cualquier cambio, lo copia en los
otros nodos y espera a que **la mayoría** lo haya guardado. Si se cae su nodo, el proceso se levanta
en otro nodo y recupera el estado desde esas copias.

## Lo que decidimos y por qué

### 1. Modelo de concurrencia: un actor por vuelo, por usuario y por interés

Usamos **paso de mensajes entre actores** (procesos de Erlang, `GenServer`). Cada vuelo es un
proceso, y sus reservas y compras viven adentro de él. Cada usuario y cada alerta de vuelo
(`InteresVuelo`) también es un proceso.

Un proceso atiende los mensajes de su *mailbox* **de a uno**. Si dos personas quieren el último
asiento al mismo tiempo, sus pedidos se encolan en el mailbox del vuelo y se resuelven en orden: no
hacen falta locks y no hay condiciones de carrera sobre los asientos.

> *Motivo:* "lo más simple es tenerlo dentro de Vuelo, de esta manera además aprovechamos el mailbox
> de Vuelo y no tenemos que solucionar las condiciones de carrera".

### 2. CAP: priorizamos la consistencia antes que la disponibilidad (sin sobreventa)

El requisito que guía todo el diseño es que **nunca se venda dos veces el mismo asiento** y que
**no se pierda una reserva ni una compra confirmada**. Por eso, ante una partición de red, el sistema
elige **consistencia (C) por sobre disponibilidad (A)**: prefiere contestar "no disponible" (HTTP 503)
antes que confirmar algo que después pueda contradecirse.

> *Motivo:* "Cualquier cambio de estado requiere una validación para estar seguro de no generar
> sobreventa." / "prefiero recuperar el estado que seguir vendiendo asientos."

La única excepción son las alertas de vuelos (ver el punto 7).

### 3. Replicación pasiva: un solo proceso decide, los demás nodos guardan copias

Hay **un único** proceso por vuelo en todo el cluster (el "dueño"), y cada nodo guarda una **copia**
de su estado. Las copias no deciden nada: solo guardan lo que el dueño les manda.

La alternativa era la replicación **activa**: cada nodo corre su propio proceso del vuelo y todos
procesan cada pedido. Para que no se contradigan hace falta que todos procesen los pedidos en el
mismo orden, lo que exige un algoritmo de consenso (Raft o similar).

> *Motivo:* es más difícil gestionar dos pedidos a la vez sobre el mismo vuelo en varios lugares que
> dejar que lo ordene directamente el mailbox de un único proceso (se apoya en el punto 1).

### 4. Una escritura se confirma recién cuando la guardó la mayoría

Cuando el `Vuelo` acepta una reserva o una compra, manda su estado completo a la copia de **cada**
nodo, en paralelo, y **recién cuando lo guardaron más de la mitad de los nodos** (2 de 3) le contesta
al cliente y manda los mails.

Si contestara antes de copiar y el nodo se cayera en ese instante, la compra confirmada se perdería
y el asiento podría revenderse. Con la mayoría, cualquier conjunto de nodos que sobreviva tiene al
menos una copia con el último estado confirmado.

Cada estado lleva una **versión** (`{época, nodo, contador}`). Las copias solo aceptan versiones más
nuevas que la que tienen, y al restaurar se toma la más alta.

### 5. Partición de red: la minoría deja de escribir

Si la red se parte, el lado con **menos de la mitad** de los nodos no logra juntar la mayoría del
punto 4 y **rechaza todas las escrituras** con 503. Además, Horde (con `UniformQuorumDistribution`)
no deja que la minoría cree ni relance procesos. El lado con mayoría sigue funcionando normalmente.

Así es imposible que los dos lados vendan el mismo asiento a la vez: como mucho uno tiene mayoría.
Para que "la mitad" no cambie durante una partición, el cluster tiene una **lista fija de miembros**,
y los nodos caídos también cuentan.

> *Motivo:* "prefiero perder disponibilidad y mantener lo más posible la consistencia".

### 6. Recuperación ante la caída de un nodo

Si se cae un nodo, **Horde** relanza en los nodos vivos los vuelos y usuarios que vivían ahí. El
proceso relanzado pide su estado a las copias de los demás nodos, toma la **versión más alta** y sigue
atendiendo con todas sus reservas. Mientras no logra juntar respuestas de la mayoría, queda
"restaurando" y contesta 503.

Cuando el nodo vuelve, un **sincronizador** le vuelve a crear las copias que le faltan, y Horde le
devuelve los procesos que le corresponden.

> *Motivo:* la consigna exige no perder reservas si se cae un nodo, y el estado vive solo en memoria
> (no se puede persistir en disco): la única forma de recuperarlo es desde los otros nodos.

### 7. Las alertas de vuelos (`InteresVuelo`) no tienen copias

Una alerta ("avisame si aparece un vuelo EZE → COR en diciembre") es un proceso ubicado por Horde,
sin copias de su estado. Si se cae su nodo, Horde la relanza con los mismos datos de arranque, pero
olvida de qué vuelos ya avisó y los vuelve a avisar. Eso no llega al usuario como un mail repetido:
el `Usuario`, que sí tiene copias, reconoce el vuelo y lo descarta (punto 9).

> *Motivo:* "si se manda un mail nuevamente no pasa nada" / "es preferible avisar dos veces que no
> avisar nunca".

### 8. Notificaciones desacopladas: PubSub y mails en un proceso aparte

- Cuando se crea un vuelo, se publica en un **PubSub distribuido**, en un tópico por ruta y mes
  (`EZE:COR:2026-12`). Cada alerta se suscribe solo a su tópico y, al nacer, además revisa los vuelos
  que ya existían.
  > *Motivo:* tópico por ruta "para ahorrar procesamiento con filtros innecesarios"; revisar los
  > existentes porque una alerta creada después no vio lo que ya se publicó.
- Los mails los manda un **`Task` aparte**, supervisado, que reintenta hasta que sale. El `Usuario`
  lo encarga y no espera al servidor de mail. Para los avisos de oferta, la tarea además le pregunta
  al `Vuelo` si la oferta sigue vigente y quedan asientos antes de mandar, y después le informa el
  resultado al `Usuario` (punto 9).
  > *Motivo:* "prefiero que el envío de mails quede desacoplado" / "si o si tiene que salir ese mail".

### 9. Un solo aviso de oferta por usuario y vuelo

Dos alertas del mismo usuario pueden coincidir con el mismo vuelo, y una alerta relanzada vuelve a
detectar vuelos que ya avisó. Para que el usuario reciba **un solo mail por vuelo**, el `Usuario`
registra cada aviso de oferta bajo el `vuelo_id`, y lo guarda con mayoría en sus copias, igual que
el resto de su estado. Las coincidencias repetidas encuentran ese registro y no generan otro mail.

El aviso pasa por tres estados: **pendiente** (encargado), **aceptado** (el proveedor de mail lo
recibió) u **oferta cerrada** (venció o se agotaron los asientos antes de mandarlo). Si el `Usuario`
se cae y se restaura, vuelve a lanzar los pendientes.

Puede pasar que el mail ya haya salido pero que el `Usuario` no haya llegado a guardar "aceptado".
Para que ese reintento no mande un segundo mail, se usa **Resend** por SMTP con una **clave de
idempotencia** por usuario y vuelo: Resend descarta el segundo envío con la misma clave durante
24 horas. La tarea del mail coordina los reintentos. Si ya sabe que Resend aceptó el mail, solo
reintenta avisarle al `Usuario`, sin volver a mandarlo.

> *Motivo:* "dos alertas superpuestas deberían de generar un solo aviso". Resend por SMTP, por menor
> costo de implementación, porque "el proyecto ya usa Swoosh con SMTP". Reintentar desde la tarea
> "porque la tarea ya sabe que Resend aceptó el correo y puede volver a avisarle al usuario sin
> mandar otro mail".

### 10. Escalado manual y monitoreo por nodo

- **Agregar un nodo:** se lo suma a la lista de miembros y se lo levanta. Horde le reparte procesos y
  el sincronizador le crea las copias. **Sacar un nodo:** `AlwaysThursday.dar_de_baja_nodo/1`.
- **Monitoreo:** cada nodo tiene un `MonitorDeCarga` que mide pedidos por segundo (de los últimos 5 s,
  para que se vean las ráfagas), duración promedio,
  vuelos y usuarios del nodo, procesos y cola de ejecución. Cada 5 s lo escribe en el log y avisa con
  un *warning* si hay un **pico** (más de 50 pedidos por segundo). `GET /api/monitoreo` junta el
  resumen de todos los nodos y marca los caídos.

> *Motivo:* manual "porque era más sencillo de gestionar" (la consigna da el escalado automático como
> bonus).

### 11. Despliegue en Docker con un balanceador

Cada nodo corre en su propio contenedor (`nodo1`, `nodo2`, `nodo3`). Un **nginx** reparte los pedidos
entre los tres (round-robin) y deja de mandarle a un nodo caído. El front (React) también corre en el
compose.

> *Motivo:* "para hacerlo más real". Además, los nodos se descubren con libcluster (Gossip por
> multicast), que no funciona con varios nodos en una misma PC con Windows.

## Componentes

| Componente | Qué es | Qué hace |
|---|---|---|
| `Vuelo` | `GenServer`, uno por vuelo en el cluster, ubicado por Horde | Dueño de los asientos, las reservas y las compras. Cierra la oferta por tiempo o cuando se vende todo, y avisa a las reservas canceladas. |
| `Usuario` | `GenServer`, uno por usuario en el cluster, ubicado por Horde | Guarda las compras, las cancelaciones, los vuelos que coincidieron con sus alertas y el estado de cada aviso de oferta. Encarga los mails. |
| `InteresVuelo` | `GenServer`, uno por alerta, ubicado por Horde, sin copias | Escucha el tópico de su ruta y le avisa al `Usuario` cada vuelo que coincide. |
| `VueloRespaldo` / `UsuarioRespaldo` | `GenServer`, una copia por vuelo/usuario en **cada** nodo | Guardan el último estado confirmado (solo versiones más nuevas) y lo entregan al restaurar. |
| Grupos `:pg` | Un grupo por vuelo/usuario | Permiten que el dueño encuentre sus copias en todos los nodos. |
| `VueloSincronizador` / `UsuarioSincronizador` | `GenServer`, uno por nodo | Al arrancar y cuando aparece un nodo, crean las copias que faltan. |
| Horde (`Horde.Registry` + `Horde.DynamicSupervisor`) | Registro y supervisor distribuidos | Ubican cada proceso por su id desde cualquier nodo y los relanzan en otro nodo si se cae el suyo. |
| libcluster (Gossip) | Formación del cluster | Los nodos se descubren y se conectan solos. |
| `Phoenix.PubSub` | Publicador/suscriptor distribuido | Avisa la creación de vuelos a las alertas de esa ruta y mes. |
| `EnvioMail` | `Task` bajo un `DynamicSupervisor` | Manda un mail por SMTP (Resend) y se reintenta si falla. En las ofertas, verifica la vigencia antes de mandar e informa el resultado al `Usuario`. |
| `MonitorDeCarga` | `GenServer`, uno por nodo | Mide la carga del nodo y detecta picos. |
| API REST (Phoenix) + fachada `AlwaysThursday` | Capa web | Valida los pedidos y llama a los procesos a través de la fachada. |
| nginx | Balanceador | Reparte los pedidos HTTP entre los nodos vivos. |
| Front (React + Vite) | Cliente de prueba | Interfaz para crear usuarios, vuelos y alertas, reservar y comprar. |

### API REST

| Método y ruta | Qué hace |
|---|---|
| `POST /api/usuarios` | Crea un usuario. |
| `POST /api/usuarios/:usuario_id/intereses` | Crea una alerta de vuelo para el usuario. |
| `GET /api/usuarios/:usuario_id/vuelos_coincidentes` | Vuelos que coincidieron con sus alertas. |
| `POST /api/vuelos` | Publica un vuelo. |
| `GET /api/vuelos/:vuelo_id` | Datos del vuelo y su oferta. |
| `POST /api/vuelos/:vuelo_id/reservas` | Reserva un asiento. |
| `POST /api/vuelos/:vuelo_id/reservas/:usuario_id/compra` | Compra la reserva (todo o nada). |
| `GET /api/monitoreo` | Carga de cada nodo y picos. |

Errores: **400** si el pedido es inválido, **404** si el vuelo o el usuario no existe, **409** por reglas del negocio (por ejemplo, ya
tenés una reserva) y **503** cuando no hay mayoría, mientras se restaura o mientras el vuelo cierra.

## Comunicación entre componentes

| De → a | Cómo | Para qué |
|---|---|---|
| Cliente → nginx → cualquier nodo | HTTP | Cualquier nodo atiende cualquier pedido. |
| Fachada → `Vuelo` / `Usuario` | `call` sincrónico, ubicado por `Horde.Registry` | Reservar, comprar, consultar. El proceso puede estar en otro nodo. |
| `Vuelo` / `Usuario` → sus copias | `call` a **todas** las copias en paralelo; se espera a la mayoría | Replicar cada cambio antes de confirmarlo (punto 4). |
| `Vuelo` / `Usuario` relanzado → copias | `call` a todas; se toma la versión más alta | Restaurar el estado (punto 6). |
| `Vuelo` → `InteresVuelo` | PubSub (`broadcast`) | Avisar que se creó un vuelo en esa ruta y mes. |
| `InteresVuelo` → `Usuario` | `call`, reintenta cada 1 s si el usuario no está disponible | Avisar un vuelo coincidente y estar seguro de que se guardó. |
| `Vuelo` → `Usuario` | `cast`, después de confirmar con la mayoría | Avisar una compra confirmada o, al cerrar, una reserva cancelada. |
| `Usuario` → `EnvioMail` | Se lanza un `Task` supervisado | Mandar el mail sin esperar al SMTP. |
| `EnvioMail` → `Vuelo` | `call` (consulta) | Antes de un aviso de oferta: ¿sigue vigente y quedan asientos? |
| `EnvioMail` → `Usuario` | `call`, reintenta cada 1 s hasta que se guarde con mayoría | Informar si el aviso de oferta quedó aceptado o con la oferta cerrada. |
| Endpoint → `MonitorDeCarga` | `:telemetry` en cada pedido; `GET /api/monitoreo` llama al monitor de cada nodo | Medir la carga y juntar el resumen del cluster. |

### Ejemplo: una compra

```mermaid
sequenceDiagram
    participant C as Cliente
    participant N3 as nodo3 (Endpoint)
    participant V as Vuelo v1 (nodo1)
    participant R1 as copia en nodo1
    participant R2 as copia en nodo2
    participant R3 as copia en nodo3
    participant U as Usuario u7
    participant M as Task EnvioMail

    C->>N3: POST /api/vuelos/v1/reservas/u7/compra
    N3->>V: comprar (call, Horde.Registry lo ubica)
    Note over V: valida asientos en su mailbox,<br>de a un pedido por vez
    par estado completo con versión nueva
        V->>R1: guardá
        V->>R2: guardá
        V->>R3: guardá
    end
    R1-->>V: guardado
    R2-->>V: guardado
    Note over V: 2 de 3 = mayoría:<br>la compra queda confirmada
    V-->>N3: ok
    N3-->>C: 201
    V-)U: compra confirmada (cast)
    U->>M: mail de compra confirmada
```

## Despliegue: nodos, copias y comunicación

```mermaid
flowchart TB
    CLIENTE(["Navegador<br>front React · Vite :5173 (contenedor front)<br>proxy /api → balanceador:4000"])
    NGINX["nginx · balanceador :4000<br>round-robin · resolución dinámica<br>saltea nodos caídos"]
    SMTP["Resend · SMTP"]

    CLIENTE -- "/api/..." --> NGINX

    subgraph CLUSTER["cluster Erlang · libcluster Gossip · Horde (lista fija: nodo1, nodo2, nodo3)"]
        direction LR

        subgraph N1["nodo1 · :4001"]
            EP1["Endpoint + fachada"]
            MON1(["MonitorDeCarga"])
            V1(["Vuelo v1<br>el dueño, decide<br>confirma con 2 de 3 copias"])
            CV1A[("copia de v1")]
            CU7A[("copia de u7")]
        end

        subgraph N2["nodo2 · :4002"]
            EP2["Endpoint + fachada"]
            MON2(["MonitorDeCarga"])
            U7(["Usuario u7<br>dueño de u7<br>confirma con 2 de 3 copias"])
            CV1B[("copia de v1")]
            CU7B[("copia de u7")]
            MAIL(["Task EnvioMail"])
        end

        subgraph N3["nodo3 · :4003"]
            EP3["Endpoint + fachada"]
            MON3(["MonitorDeCarga"])
            I3(["InteresVuelo i3<br>de u7 · EZE → COR · 2026-12<br>sin copias"])
            CV1C[("copia de v1")]
            CU7C[("copia de u7")]
        end
    end

    NGINX --> EP1
    NGINX --> EP2
    NGINX --> EP3

    EP3 -- "comprar en v1<br>Horde.Registry lo ubica" --> V1

    V1 -- "guardá este estado" --> CV1A
    V1 -- "guardá este estado" --> CV1B
    V1 -- "guardá este estado" --> CV1C

    U7 -- "guardá este estado" --> CU7A
    U7 -- "guardá este estado" --> CU7B
    U7 -- "guardá este estado" --> CU7C

    V1 -. "PubSub: vuelo_creado" .-> I3
    I3 -- "avisá vuelo coincidente" --> U7
    U7 -- "encargá el aviso de oferta" --> MAIL
    MAIL -- "¿sigue vigente?" --> V1
    MAIL -- "mail con clave por usuario y vuelo" --> SMTP
    MAIL -- "resultado, se guarda con quórum" --> U7

    EP2 -. "GET /api/monitoreo<br>resumen de cada nodo" .-> MON1
    EP2 -.-> MON2
    EP2 -.-> MON3
```

- El navegador pasa por el proxy de Vite hasta nginx, que reparte los pedidos round-robin entre los
  tres Endpoints y saltea a los nodos caídos.
- Cualquier nodo atiende cualquier pedido: en el ejemplo, la compra entra por `nodo3` y
  `Horde.Registry` ubica al `Vuelo v1`, que vive en `nodo1`.
- Escritura con quórum: el dueño (`Vuelo`/`Usuario`) manda el estado completo a su copia en **cada**
  nodo y confirma cuando la guardaron más de la mitad de los miembros (2 de 3). Si se cae `nodo1`,
  Horde relanza `v1` en otro nodo y se restaura desde las copias de los demás.
- Los avisos de interés cruzan nodos: `v1` publica en el PubSub distribuido, el `InteresVuelo` de
  `nodo3` lo recibe y avisa a `u7` en `nodo2`, que registra el aviso y encarga el mail. La tarea
  consulta a `v1`, manda el mail por Resend y le informa el resultado a `u7`.
- El nodo que atiende `GET /api/monitoreo` le pide el resumen al `MonitorDeCarga` de cada nodo.

## Árbol de supervisión de un nodo

Este árbol se repite en cada nodo. Lo violeta (Horde) se coordina entre los tres. Las líneas
punteadas no son supervisión: muestran que cada copia se une a su grupo `:pg` y que el
`Vuelo`/`Usuario` escribe y restaura desde las copias.

```mermaid
flowchart TB
    APP["AlwaysThursday.Supervisor<br>(raíz, :one_for_one)<br>se repite en cada nodo: nodo1..3"]

    APP -- 1º --> CLUS["Cluster.Supervisor<br>libcluster · Gossip<br>busca y conecta los otros nodos"]
    APP -- 2º --> MON(["MonitorDeCarga<br>GenServer · restart: :permanent<br>handler :telemetry · reporte cada 5 s<br>pico: más de 50 req/s"])
    APP -- 3º --> VTAR["VueloTareasSupervisor<br>Task.Supervisor<br>rondas de escritura y lectura de copias"]
    APP -- 4º --> UTAR["UsuarioTareasSupervisor<br>Task.Supervisor<br>rondas de escritura y lectura de copias"]
    APP -- 5º --> CROOT["CopiasRootSupervisor<br>Supervisor :rest_for_one"]
    APP -- 6º --> HVREG["HordeVueloRegistry<br>Horde.Registry :unique · miembros: lista fija<br>clave: vuelo_id · valor: {origen, destino}"]
    APP -- 7º --> HVSUP["HordeVueloSupervisor<br>Horde.DynamicSupervisor :one_for_one<br>UniformQuorumDistribution · redistribución :active<br>10 000 reinicios en 1 s"]
    APP -- 8º --> HUREG["HordeUsuarioRegistry<br>Horde.Registry :unique · miembros: lista fija<br>clave: usuario_id"]
    APP -- 9º --> HUSUP["HordeUsuarioSupervisor<br>Horde.DynamicSupervisor :one_for_one<br>UniformQuorumDistribution · redistribución :active<br>10 000 reinicios en 1 s"]
    APP -- 10º --> IROOT["InteresVueloRootSupervisor<br>Supervisor :rest_for_one"]
    APP -- 11º --> ESUP["EnvioMailSupervisor<br>DynamicSupervisor :one_for_one<br>máx. 100 reinicios en 10 s"]
    APP -- 12º --> EP["AlwaysThursdayWeb.Endpoint<br>Phoenix + Bandit · puerto 4000 + N del nodo<br>(nodo2 → 4002) · detrás de nginx :4000"]

    CROOT -- 1º --> PG["AlwaysThursday.GruposDeCopias<br>scope :pg<br>grupos {:vuelo, id} y {:usuario, id}"]
    CROOT -- 2º --> CENT["CopiasEntidadesSupervisor<br>Supervisor :one_for_one"]
    CENT --> VRROOT["VueloRespaldoRootSupervisor<br>Supervisor :rest_for_one"] & URROOT["UsuarioRespaldoRootSupervisor<br>Supervisor :rest_for_one"]
    VRROOT -- 1º --> VRSUP["VueloRespaldoSupervisor<br>DynamicSupervisor :one_for_one"]
    VRROOT -- 2º --> VSINC(["VueloSincronizador<br>GenServer · al arrancar y en cada :nodeup"])
    URROOT -- 1º --> URSUP["UsuarioRespaldoSupervisor<br>DynamicSupervisor :one_for_one"]
    URROOT -- 2º --> USINC(["UsuarioSincronizador<br>GenServer · al arrancar y en cada :nodeup"])
    VRSUP --> VR1(["VueloRespaldo v1<br>copia · restart: :transient"]) & VR2(["VueloRespaldo v2 ..."])
    URSUP --> UR1(["UsuarioRespaldo u1<br>copia · restart: :transient"]) & UR2(["UsuarioRespaldo u2 ..."])
    VR1 -. se une a {:vuelo, v1} .-> PG
    UR1 -. se une a {:usuario, u1} .-> PG

    HVSUP --> V1(["Vuelo v1<br>restart: :transient<br>escribe con quórum en las copias"]) & V2(["Vuelo v2 ..."])
    HUSUP --> U1(["Usuario u1<br>restart: :permanent<br>escribe con quórum en las copias"]) & U2(["Usuario u2 ..."])
    V1 -. escribe y restaura .-> VR1
    U1 -. escribe y restaura .-> UR1

    IROOT -- 1º --> PUBSUB["AlwaysThursday.PubSub<br>Phoenix.PubSub<br>tópico: ORIGEN:DESTINO:AAAA-MM"]
    IROOT -- 2º --> HIREG["HordeInteresVueloRegistry<br>Horde.Registry :unique · miembros: lista fija<br>clave: interes_vuelo_id<br>valor: usuario_id, origen, destino, fecha, mes"]
    IROOT -- 3º --> HISUP["HordeInteresVueloSupervisor<br>Horde.DynamicSupervisor :one_for_one<br>UniformQuorumDistribution · redistribución :passive"]
    HISUP --> I1(["InteresVuelo i1<br>restart: :permanent<br>sin copias"]) & I2(["InteresVuelo i2 ..."])
    ESUP --> M1(["Task EnvioMail m1<br>restart: :transient"]) & M2(["Task EnvioMail m2 ..."])

    APP:::sup
    CROOT:::sup
    CENT:::sup
    VRROOT:::sup
    URROOT:::sup
    VRSUP:::sup
    URSUP:::sup
    IROOT:::sup
    ESUP:::sup
    VTAR:::sup
    UTAR:::sup
    HVSUP:::horde
    HUSUP:::horde
    HISUP:::horde
    HVREG:::horde
    HUREG:::horde
    HIREG:::horde
    PG:::reg
    PUBSUB:::ps
    EP:::web
    CLUS:::cluster
    MON:::mon
    V1:::proc
    V2:::proc
    U1:::proc
    U2:::proc
    I1:::proc
    I2:::proc
    VR1:::copia
    VR2:::copia
    UR1:::copia
    UR2:::copia
    VSINC:::copia
    USINC:::copia
    M1:::task
    M2:::task

    classDef sup fill:#dbeafe,stroke:#1e40af,color:#000
    classDef reg fill:#fef3c7,stroke:#92400e,color:#000
    classDef proc fill:#dcfce7,stroke:#166534,color:#000
    classDef ps fill:#fce7f3,stroke:#9d174d,color:#000
    classDef web fill:#e0e7ff,stroke:#3730a3,color:#000
    classDef task fill:#ffedd5,stroke:#9a3412,color:#000
    classDef horde fill:#ede9fe,stroke:#6d28d9,color:#000
    classDef copia fill:#ccfbf1,stroke:#0f766e,color:#000
    classDef cluster fill:#f1f5f9,stroke:#334155,color:#000
    classDef mon fill:#fee2e2,stroke:#991b1b,color:#000
```

## Limitaciones conocidas

Las aceptamos a sabiendas. En ninguna se rompe la regla de no sobrevender: lo que se pierde es
disponibilidad, o hay un aviso de más.

- **Procesos que pasaron por una partición pueden perderse en la caída siguiente.** Si un nodo queda
  aislado y la partición se cura, los vuelos que vivían en él quedan fuera del control de Horde: si
  ese nodo se vuelve a caer, no se relanzan y dan 404, aunque sus copias con las reservas siguen en
  los otros nodos. La causa son comportamientos de Horde 0.10.0 ante una partición (la minoría no
  apaga sus procesos por un bug conocido, y al curar, el proceso que pierde el conflicto de nombres
  se reinicia fuera del supervisor distribuido). Se reproduce con la prueba 7 del `README.md` seguida
  de `docker compose kill nodo1`.
  > *Motivo:* "Vamos con la opción A si solamente es una limitación de Horde."
- **Una escritura rechazada puede "resucitar".** Si una escritura no junta mayoría, el cliente recibe
  503, pero el cambio pudo haber quedado en alguna copia. Si el proceso muere justo después, la
  restauración puede tomar esa versión. No hay sobreventa porque el cambio ya se había validado, y si
  el cliente reintenta recibe "ya tenés una reserva".
  > *Motivo:* "no es tan catastrófico siempre y cuando Juan intente comprar de nuevo y le dé error que
  > ya compró."
- **Un vuelo relanzado justo cuando se conecta un nodo podría arrancar como nuevo.** Antes de
  decidir que un vuelo es nuevo, el proceso espera hasta 300 ms a ver sus copias. La ventana se achica
  pero no desaparece, y como costo cada nodo crea como máximo unos 3 vuelos o usuarios por segundo.
  > *Motivo:* "es un caso súper específico y poco probable" / "por consistencia".
- **Pasadas 24 horas, un aviso de oferta puede llegar dos veces.** Si el resultado de un aviso
  quedó sin guardar y la oferta sigue vigente después de la ventana de idempotencia de Resend, el
  sistema reintenta igual.
  > *Motivo:* "El usuario todavía puede enterarse a tiempo, pero podría recibir un segundo correo si
  > Resend ya había aceptado el primero".
- **Escalar no acelera el vuelo más demandado:** es un único proceso. Además, cada nodo nuevo agrega
  una copia, y cada escritura espera a la mayoría de todas.
- **Una partición tarda ~60 s en detectarse** (el `net_ticktime` de Erlang). Mientras tanto, los
  pedidos a procesos del nodo aislado esperan hasta su timeout. Una caída (`kill`) se detecta al
  instante.
- **Las lecturas no piden mayoría:** un `GET` en la minoría puede devolver un estado viejo.
- **Sacar un nodo es un paso manual** (`dar_de_baja_nodo/1`), por la decisión del punto 10.
- **Hay dependencias con vulnerabilidades conocidas sin actualizar** (`plug`, `idna`, `phoenix`). La
  consigna deja la seguridad fuera de esta etapa.
  > *Motivo:* "en ningún momento nos van a medir vulnerabilidades".
