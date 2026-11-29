import { useEffect, useState } from 'react'
import { Badge, Button, Card, Container, Group, SimpleGrid, Stack, Text, Title } from '@mantine/core'
import { llamarApi } from '../api.js'

const INTERVALO_ACTUALIZACION_MS = 5000

// Pruebas que se disparan desde esta página. Las caídas de nodos no se pueden hacer desde el
// navegador: están en scripts/pruebas_cluster.exs.
const CANTIDAD_PEDIDOS_CARGA = 2000
const PEDIDOS_SIMULTANEOS_CARGA = 50
const CANTIDAD_COMPRADORES = 100
// Dirección de prueba de Resend: simula la entrega sin rebotes.
const MAIL_DE_PRUEBA = 'delivered@resend.dev'

function vueloDePrueba(asientosVentana, asientosPasillo, asientosCentro) {
  return {
    vuelo_nombre: 'PRUEBA',
    vuelo_avion: 'A320',
    vuelo_origen: 'EZE',
    vuelo_destino: 'BRC',
    vuelo_fecha_salida: '2027-03-10',
    vuelo_fecha_llegada: '2027-03-10',
    vuelo_hora_salida: '10:00:00',
    vuelo_hora_llegada: '12:00:00',
    vuelo_asiento_ventana: asientosVentana,
    vuelo_asiento_pasillo: asientosPasillo,
    vuelo_asiento_centro: asientosCentro,
    vuelo_tiempo_oferta_minutos: 1440,
  }
}

// Corre `tarea(elemento)` para cada elemento, con hasta `maximoSimultaneos` a la vez, y devuelve
// los resultados en el mismo orden.
async function enParalelo(elementos, maximoSimultaneos, tarea) {
  const resultados = new Array(elementos.length)
  let siguienteIndice = 0

  async function trabajador() {
    while (siguienteIndice < elementos.length) {
      const indice = siguienteIndice
      siguienteIndice = siguienteIndice + 1
      resultados[indice] = await tarea(elementos[indice])
    }
  }

  const trabajadores = []
  for (let numero = 0; numero < maximoSimultaneos; numero = numero + 1) {
    trabajadores.push(trabajador())
  }
  await Promise.all(trabajadores)
  return resultados
}

function contarPorEstado(respuestas) {
  const conteo = {}
  for (const respuesta of respuestas) {
    conteo[respuesta.status] = (conteo[respuesta.status] || 0) + 1
  }
  return conteo
}

function TarjetaNodo({ nodo }) {
  const disponible = nodo.estado !== 'no_disponible'
  let colorBorde = 'var(--mantine-color-gray-3)'
  if (!disponible) colorBorde = 'var(--mantine-color-gray-6)'
  else if (nodo.pico) colorBorde = 'var(--mantine-color-red-6)'

  return (
    <Card
      withBorder
      radius="md"
      padding="lg"
      style={{ borderColor: colorBorde, borderWidth: 2, opacity: disponible ? 1 : 0.6 }}
    >
      <Group justify="space-between" mb="sm">
        <Text fw={700}>{nodo.nodo}</Text>
        {!disponible && <Badge color="gray">No disponible</Badge>}
        {disponible && nodo.pico && <Badge color="red">Pico</Badge>}
        {disponible && !nodo.pico && <Badge color="green">Normal</Badge>}
      </Group>

      {disponible && (
        <Stack gap={4}>
          <Fila etiqueta="Pedidos por segundo (últimos 5 s)" valor={nodo.requests_por_segundo} />
          <Fila etiqueta="Duración promedio" valor={`${nodo.duracion_promedio_ms} ms`} />
          <Fila etiqueta="Vuelos en este nodo" valor={nodo.vuelos} />
          <Fila etiqueta="Usuarios en este nodo" valor={nodo.usuarios} />
          <Fila etiqueta="Procesos de la VM" valor={nodo.procesos} />
          <Fila etiqueta="Run queue" valor={nodo.run_queue} />
        </Stack>
      )}
    </Card>
  )
}

function Fila({ etiqueta, valor }) {
  return (
    <Group justify="space-between">
      <Text size="sm" c="dimmed">{etiqueta}</Text>
      <Text size="sm" fw={600}>{valor}</Text>
    </Group>
  )
}

export default function Monitoreo() {
  const [nodos, setNodos] = useState([])
  const [ultimaActualizacion, setUltimaActualizacion] = useState(null)
  const [errorMonitoreo, setErrorMonitoreo] = useState(null)
  const [pruebaEnCurso, setPruebaEnCurso] = useState(null)
  const [registro, setRegistro] = useState([])

  useEffect(() => {
    let activo = true

    async function actualizar() {
      const respuesta = await llamarApi('GET', '/monitoreo')
      if (!activo) return
      if (respuesta.status === 200) {
        setNodos(respuesta.data.nodos)
        setErrorMonitoreo(null)
      } else {
        setErrorMonitoreo(`El monitoreo respondió ${respuesta.status}`)
      }
      setUltimaActualizacion(new Date())
    }

    actualizar()
    const intervalo = setInterval(actualizar, INTERVALO_ACTUALIZACION_MS)
    return () => {
      activo = false
      clearInterval(intervalo)
    }
  }, [])

  function anotar(texto) {
    setRegistro((anterior) => [...anterior, texto])
  }

  async function generarCarga() {
    setPruebaEnCurso('carga')
    setRegistro([])
    anotar('Creando un vuelo para consultar…')
    const creacion = await llamarApi('POST', '/vuelos', vueloDePrueba(2, 2, 2))
    if (creacion.status !== 201) {
      anotar(`✘ No se pudo crear el vuelo (respondió ${creacion.status})`)
      setPruebaEnCurso(null)
      return
    }

    const vueloId = creacion.data.vuelo_id
    anotar(`Mandando ${CANTIDAD_PEDIDOS_CARGA} consultas, ${PEDIDOS_SIMULTANEOS_CARGA} a la vez…`)
    const inicio = performance.now()
    const numeros = Array.from({ length: CANTIDAD_PEDIDOS_CARGA }, (_valor, indice) => indice)
    const respuestas = await enParalelo(numeros, PEDIDOS_SIMULTANEOS_CARGA, () =>
      llamarApi('GET', `/vuelos/${vueloId}`),
    )
    const segundos = (performance.now() - inicio) / 1000
    const pedidosPorSegundo = Math.round(CANTIDAD_PEDIDOS_CARGA / segundos)

    anotar(`Listo en ${segundos.toFixed(1)} s (~${pedidosPorSegundo} pedidos/s en total, repartidos entre los nodos)`)
    anotar(`Respuestas: ${JSON.stringify(contarPorEstado(respuestas))}`)
    setPruebaEnCurso(null)
  }

  async function probarSobreventa() {
    setPruebaEnCurso('sobreventa')
    setRegistro([])
    anotar('Creando un vuelo con 10 asientos…')
    const creacion = await llamarApi('POST', '/vuelos', vueloDePrueba(4, 3, 3))
    if (creacion.status !== 201) {
      anotar(`✘ No se pudo crear el vuelo (respondió ${creacion.status})`)
      setPruebaEnCurso(null)
      return
    }
    const vueloId = creacion.data.vuelo_id

    anotar(`Creando ${CANTIDAD_COMPRADORES} usuarios…`)
    const numeros = Array.from({ length: CANTIDAD_COMPRADORES }, (_valor, indice) => indice)
    const usuarios = await enParalelo(numeros, 20, () =>
      llamarApi('POST', '/usuarios', { mail_usuario: MAIL_DE_PRUEBA }),
    )
    const usuariosIds = usuarios
      .filter((respuesta) => respuesta.status === 201)
      .map((respuesta) => respuesta.data.usuario_id)
    anotar(`${usuariosIds.length} usuarios creados`)

    anotar('Todos reservan a la vez (una reserva no ocupa asiento)…')
    const reservas = await enParalelo(usuariosIds, CANTIDAD_COMPRADORES, (usuarioId) =>
      llamarApi('POST', `/vuelos/${vueloId}/reservas`, { usuario_id: usuarioId }),
    )
    anotar(`Reservas: ${JSON.stringify(contarPorEstado(reservas))}`)

    anotar('Todos compran 1 asiento a la vez…')
    const compras = await enParalelo(usuariosIds, CANTIDAD_COMPRADORES, (usuarioId) =>
      llamarApi('POST', `/vuelos/${vueloId}/reservas/${usuarioId}/compra`, { cualquiera: 1 }),
    )
    const conteoCompras = contarPorEstado(compras)
    const vendidos = conteoCompras[201] || 0
    anotar(`Compras: ${JSON.stringify(conteoCompras)}`)
    anotar(vendidos === 10 ? '✔ Se vendieron exactamente 10 asientos' : `✘ Se vendieron ${vendidos} asientos`)
    setPruebaEnCurso(null)
  }

  return (
    <Container size="lg" py="xl">
      <Group justify="space-between" mb="md">
        <Title order={2}>Monitoreo del cluster</Title>
        <Text size="sm" c="dimmed">
          Se actualiza cada 5 s
          {ultimaActualizacion && ` · última: ${ultimaActualizacion.toLocaleTimeString()}`}
        </Text>
      </Group>

      {errorMonitoreo && <Text c="red" mb="md">{errorMonitoreo}</Text>}

      <SimpleGrid cols={{ base: 1, sm: 3 }} mb="xl">
        {nodos.map((nodo) => (
          <TarjetaNodo key={nodo.nodo} nodo={nodo} />
        ))}
      </SimpleGrid>

      <Card withBorder radius="md" padding="lg">
        <Title order={4} mb="xs">Pruebas</Title>
        <Text size="sm" c="dimmed" mb="md">
          Las caídas de nodos se prueban desde la terminal con{' '}
          <code>elixir scripts/pruebas_cluster.exs</code>. La sobreventa manda unos 100 mails a la
          dirección de prueba de Resend.
        </Text>
        <Group mb="md">
          <Button onClick={generarCarga} loading={pruebaEnCurso === 'carga'} disabled={pruebaEnCurso !== null}>
            Generar carga
          </Button>
          <Button
            color="red"
            variant="light"
            onClick={probarSobreventa}
            loading={pruebaEnCurso === 'sobreventa'}
            disabled={pruebaEnCurso !== null}
          >
            Probar sobreventa
          </Button>
        </Group>
        {registro.length > 0 && (
          <Stack gap={2} style={{ fontFamily: 'monospace', fontSize: 13 }}>
            {registro.map((linea, indice) => (
              <Text key={indice} size="sm" ff="monospace">{linea}</Text>
            ))}
          </Stack>
        )}
      </Card>
    </Container>
  )
}
