# Arquitectura

Diagramas del sistema tal como está implementado al 29 de noviembre de 2026. El detalle de cada decisión está en
[`decisiones.md`](decisiones.md) y el resumen de la distribución en
[`distribucion-en-curso.md`](distribucion-en-curso.md).

## Despliegue: nodos, copias y comunicación

```mermaid
flowchart TB
    CLIENTE(["Navegador<br>front React · Vite :5173<br>proxy /api → :4000"])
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
    U7 -- "encarga la oferta pendiente" --> MAIL
    MAIL -- "consulta vigencia y asientos" --> V1
    MAIL -- "correo con clave por usuario y vuelo" --> SMTP
    MAIL -- "comunica el resultado para guardarlo con quórum" --> U7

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
- Al publicar `v1`, la aerolínea recibe un `201` con el vuelo creado. El evento de PubSub llega a los intereses suscriptos. El procesamiento de las coincidencias y el envío de los correos pueden seguir después de esa respuesta.
- El nodo que atiende `GET /api/monitoreo` le pide el resumen al `MonitorDeCarga` de cada nodo.

## Avisos de oferta y recuperación

Si dos alertas de `u7` coinciden con `v1`, ambas llaman a `Usuario.notificar_vuelo_coincidente/2`.
El primer aviso agrega el vuelo a `vuelos_coincidentes`, la lista que consulta el frontend, y guarda
una entrada en `avisos_de_oferta` bajo el mismo `vuelo_id`. Ambos cambios se replican en una sola
escritura. El `:ok` que recibe el interés significa que `Usuario` se hizo cargo del aviso.
Las coincidencias siguientes encuentran esa entrada y reciben `:ok` sin encargar otra tarea.

| Estado en las copias de `Usuario` | Qué ocurre |
|---|---|
| `:pendiente` | Conserva el correo original y el fin de la oferta. La tarea comprueba el plazo y los asientos antes de enviar. Si el vuelo está temporalmente inaccesible, vuelve a consultarlo mientras quede tiempo. |
| `:aceptado` | Resend aceptó el mensaje por SMTP y el usuario guardó ese resultado con quórum. Hasta lograr esa escritura, la tarea viva espera un segundo entre llamadas a `Usuario.finalizar_aviso_oferta/3` y reintenta solo la confirmación. |
| `:oferta_cerrada` | La tarea detectó que venció la oferta o que se agotaron los asientos y comunicó el cierre. Si otra tarea ya obtuvo la aceptación de SMTP, prevalece `:aceptado`. |

Al restaurarse, `Usuario` relanza los pendientes. La tarea original puede seguir viva. Ambas usan
el mismo correo y la misma cabecera `Resend-Idempotency-Key`, con valor `oferta/{usuario_id}/{vuelo_id}`.
Resend conserva la clave durante 24 horas. Pasado ese plazo, si el resultado sigue incierto y la
oferta continúa vigente, el sistema reintenta y acepta el riesgo de un segundo correo. Compra
confirmada y reserva cancelada tienen su propio flujo de avisos por `cast`.
Ver las [decisiones sobre avisos de oferta](decisiones.md#2026-11-28--un-aviso-de-oferta-por-usuario-y-vuelo).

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
