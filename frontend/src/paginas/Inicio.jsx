import { useEffect, useRef, useState } from 'react'
import {
  Badge,
  Box,
  Button,
  Card,
  Container,
  Group,
  SegmentedControl,
  SimpleGrid,
  Stack,
  Text,
  TextInput,
  Title,
} from '@mantine/core'
import { notifications } from '@mantine/notifications'
import { llamarApi } from '../api.js'
import { fechaCorta, mesLargo } from '../formato.js'
import TarjetaVuelo from '../componentes/TarjetaVuelo.jsx'

const SIN_AUTOCOMPLETAR = { 'data-lpignore': 'true', 'data-1p-ignore': true, autoComplete: 'off' }

export default function Inicio({ sesion, alertas, agregarAlerta, viajes, irAReservar, sesionVencida }) {
  return (
    <>
      <Box style={{ background: 'linear-gradient(160deg, #3b5bdb, #748ffc)' }} py={40}>
        <Container size="lg">
          <Title order={2} c="white" mb={4}>¿A dónde querés volar?</Title>
          <Text c="indigo.0" mb="lg">
            Las ofertas duran poco. Dejá tu alerta y te avisamos por mail apenas aparezca un vuelo.
          </Text>
          <FormularioAlerta sesion={sesion} agregarAlerta={agregarAlerta} sesionVencida={sesionVencida} />
          {alertas.length > 0 && (
            <Group gap="xs" mt="md">
              <Text size="sm" c="white">Tus alertas:</Text>
              {alertas.map((alerta, indice) => (
                <Badge key={indice} variant="white" color="indigo" size="lg" tt="none">
                  {alerta.origen} → {alerta.destino} · {alerta.fecha ? fechaCorta(alerta.fecha) : mesLargo(alerta.mes)}
                </Badge>
              ))}
            </Group>
          )}
        </Container>
      </Box>

      <Container size="lg" pt="xl">
        <Ofertas sesion={sesion} viajes={viajes} irAReservar={irAReservar} sesionVencida={sesionVencida} />
      </Container>
    </>
  )
}

function FormularioAlerta({ sesion, agregarAlerta, sesionVencida }) {
  const [origen, setOrigen] = useState('')
  const [destino, setDestino] = useState('')
  const [modo, setModo] = useState('mes')
  const [mes, setMes] = useState('')
  const [fecha, setFecha] = useState('')
  const [errores, setErrores] = useState({})
  const [cargando, setCargando] = useState(false)

  async function crear(evento) {
    evento.preventDefault()
    setCargando(true)
    setErrores({})
    const cuerpo = {
      lugar_origen: origen.trim().toUpperCase(),
      lugar_destino: destino.trim().toUpperCase(),
    }
    if (modo === 'mes') cuerpo.mes_interes = mes
    else cuerpo.fecha_interes = fecha

    const { status, data } = await llamarApi('POST', `/usuarios/${sesion.usuario_id}/intereses`, cuerpo)
    setCargando(false)

    if (status === 201) {
      agregarAlerta({
        origen: cuerpo.lugar_origen,
        destino: cuerpo.lugar_destino,
        mes: cuerpo.mes_interes,
        fecha: cuerpo.fecha_interes,
      })
      notifications.show({
        color: 'teal',
        title: 'Alerta creada',
        message: `Te avisamos cuando haya vuelos ${cuerpo.lugar_origen} → ${cuerpo.lugar_destino}.`,
      })
      setOrigen('')
      setDestino('')
    } else if (status === 400) {
      setErrores(data.errors || {})
    } else {
      notifications.show({ color: 'red', title: 'Tu sesión venció', message: 'Ingresá de nuevo.' })
      sesionVencida()
    }
  }

  return (
    <Card shadow="lg" padding="lg" component="form" onSubmit={crear}>
      <Group align="flex-start" grow preventGrowOverflow={false} wrap="wrap">
        <TextInput
          label="Desde"
          placeholder="EZE"
          value={origen}
          onChange={(e) => setOrigen(e.currentTarget.value)}
          error={errores.lugar_origen}
          miw={120}
          {...SIN_AUTOCOMPLETAR}
        />
        <TextInput
          label="Hacia"
          placeholder="MAD"
          value={destino}
          onChange={(e) => setDestino(e.currentTarget.value)}
          error={errores.lugar_destino}
          miw={120}
          {...SIN_AUTOCOMPLETAR}
        />
        <Stack gap={4} miw={220}>
          <SegmentedControl
            size="xs"
            value={modo}
            onChange={setModo}
            data={[
              { label: 'Todo un mes', value: 'mes' },
              { label: 'Fecha exacta', value: 'fecha' },
            ]}
          />
          {modo === 'mes' ? (
            <TextInput
              type="month"
              value={mes}
              onChange={(e) => setMes(e.currentTarget.value)}
              error={errores.mes_interes || errores.fecha_interes}
              {...SIN_AUTOCOMPLETAR}
            />
          ) : (
            <TextInput
              type="date"
              value={fecha}
              onChange={(e) => setFecha(e.currentTarget.value)}
              error={errores.fecha_interes || errores.mes_interes}
              {...SIN_AUTOCOMPLETAR}
            />
          )}
        </Stack>
        <Button type="submit" size="md" mt={24} loading={cargando} maw={220}>
          Avisarme de ofertas
        </Button>
      </Group>
    </Card>
  )
}

// Se consulta seguido para que las ofertas aparezcan "en vivo" y se vea cuántos asientos quedan.
const INTERVALO_MS = 4000

function Ofertas({ sesion, viajes, irAReservar, sesionVencida }) {
  const [ofertas, setOfertas] = useState(null)
  const [estadoVuelos, setEstadoVuelos] = useState({})
  const vistos = useRef(null)

  useEffect(() => {
    let activo = true

    async function consultar() {
      const { status, data } = await llamarApi('GET', `/usuarios/${sesion.usuario_id}/vuelos_coincidentes`)
      if (!activo) return
      if (status !== 200) {
        if (status >= 500) {
          notifications.show({ color: 'red', title: 'Tu sesión venció', message: 'Ingresá de nuevo.' })
          sesionVencida()
        }
        return
      }

      // Aviso en pantalla cuando llega una oferta nueva (además del mail).
      const ids = data.map((vuelo) => vuelo.vuelo_id)
      if (vistos.current) {
        data
          .filter((vuelo) => !vistos.current.has(vuelo.vuelo_id))
          .forEach((vuelo) =>
            notifications.show({
              color: 'indigo',
              title: '¡Nueva oferta para vos!',
              message: `${vuelo.vuelo_nombre} ${vuelo.vuelo_origen} → ${vuelo.vuelo_destino}`,
            }),
          )
      }
      vistos.current = new Set(ids)
      setOfertas(data)

      const resultados = await Promise.all(ids.map((id) => llamarApi('GET', `/vuelos/${id}`)))
      if (!activo) return
      const nuevoEstado = {}
      ids.forEach((id, indice) => {
        const { status: estado, data: vuelo } = resultados[indice]
        if (estado === 200) nuevoEstado[id] = { vuelo, cerrado: false }
        else if (estado === 404) nuevoEstado[id] = { cerrado: true }
      })
      setEstadoVuelos(nuevoEstado)
    }

    consultar()
    const intervalo = setInterval(consultar, INTERVALO_MS)
    return () => {
      activo = false
      clearInterval(intervalo)
    }
  }, [sesion.usuario_id])

  if (ofertas === null) {
    return <Text c="dimmed">Buscando ofertas…</Text>
  }

  // Más recientes primero; las abiertas antes que las finalizadas.
  const ordenadas = [...ofertas].reverse().sort((a, b) => {
    const aCerrado = estadoVuelos[a.vuelo_id]?.cerrado ? 1 : 0
    const bCerrado = estadoVuelos[b.vuelo_id]?.cerrado ? 1 : 0
    return aCerrado - bCerrado
  })

  return (
    <>
      <Group justify="space-between" mb="md">
        <Title order={3}>Ofertas para vos</Title>
        <Text size="sm" c="dimmed">Se actualiza solo</Text>
      </Group>

      {ordenadas.length === 0 ? (
        <Card withBorder padding="xl">
          <Text ta="center" c="dimmed">
            Todavía no hay ofertas que coincidan con tus alertas. Cuando una aerolínea publique un
            vuelo que te sirva, aparece acá y te llega un mail.
          </Text>
        </Card>
      ) : (
        <SimpleGrid cols={{ base: 1, sm: 2 }}>
          {ordenadas.map((oferta) => {
            const estado = estadoVuelos[oferta.vuelo_id]
            const vuelo = estado?.vuelo || oferta
            const viaje = viajes[oferta.vuelo_id]
            let accion = { texto: 'Reservar', onClick: () => irAReservar(vuelo) }
            if (viaje?.estado === 'reservado') {
              accion = { texto: 'Elegir asientos', onClick: () => irAReservar(vuelo) }
            } else if (viaje?.estado === 'comprado') {
              accion = null
            }
            return (
              <Box key={oferta.vuelo_id} pos="relative">
                {viaje?.estado === 'comprado' && (
                  <Badge color="teal" pos="absolute" top={-8} right={12} style={{ zIndex: 1 }}>
                    Comprado
                  </Badge>
                )}
                <TarjetaVuelo vuelo={vuelo} cerrado={estado?.cerrado} accion={accion} />
              </Box>
            )
          })}
        </SimpleGrid>
      )}
    </>
  )
}
