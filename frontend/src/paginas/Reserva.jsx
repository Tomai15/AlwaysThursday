import { useEffect, useState } from 'react'
import {
  ActionIcon,
  Alert,
  Button,
  Card,
  Container,
  Group,
  SimpleGrid,
  Stack,
  Stepper,
  Text,
  ThemeIcon,
  Title,
} from '@mantine/core'
import { notifications } from '@mantine/notifications'
import { llamarApi } from '../api.js'
import { useAhora } from '../estado.js'
import { NOMBRE_TIPO, cuentaRegresiva, fechaCorta, horaCorta } from '../formato.js'

const DESCRIPCION_TIPO = {
  ventana: 'Con vista, contra la ventanilla',
  pasillo: 'Fácil para levantarte',
  centro: 'Entre dos asientos',
  cualquiera: 'Te asignamos el que haya libre',
}

const PASO_POR_ESTADO = { reservado: 1, comprado: 2 }

export default function Reserva({ sesion, vueloInicial, viaje, guardarViaje, volver, irAMisViajes, sesionVencida }) {
  const [vuelo, setVuelo] = useState(vueloInicial)
  const [cerrado, setCerrado] = useState(false)
  const [paso, setPaso] = useState(PASO_POR_ESTADO[viaje?.estado] || 0)
  const [asientosComprados, setAsientosComprados] = useState(viaje?.asientos || null)
  const [cargando, setCargando] = useState(false)
  const [pedido, setPedido] = useState({ ventana: 0, pasillo: 0, centro: 0, cualquiera: 0 })
  const [faltantes, setFaltantes] = useState([])
  const ahora = useAhora()

  // Disponibilidad en vivo: otros usuarios pueden estar comprando al mismo tiempo.
  useEffect(() => {
    let activo = true
    async function refrescar() {
      const { status, data } = await llamarApi('GET', `/vuelos/${vuelo.vuelo_id}`)
      if (!activo) return
      if (status === 200) setVuelo(data)
      else if (status === 404) setCerrado(true)
    }
    refrescar()
    const intervalo = setInterval(refrescar, 3000)
    return () => {
      activo = false
      clearInterval(intervalo)
    }
  }, [vuelo.vuelo_id])

  const restante = new Date(vuelo.vuelo_fin_oferta).getTime() - ahora
  const disponibles = {
    ventana: vuelo.vuelo_asiento_ventana,
    pasillo: vuelo.vuelo_asiento_pasillo,
    centro: vuelo.vuelo_asiento_centro,
  }
  const totalDisponibles = disponibles.ventana + disponibles.pasillo + disponibles.centro
  const totalPedido = pedido.ventana + pedido.pasillo + pedido.centro + pedido.cualquiera

  async function reservar() {
    setCargando(true)
    const { status, data } = await llamarApi('POST', `/vuelos/${vuelo.vuelo_id}/reservas`, {
      usuario_id: sesion.usuario_id,
    })
    setCargando(false)
    if (status === 201 || status === 409) {
      // 409: ya tenía una reserva en este vuelo; sigue al paso de asientos igual.
      guardarViaje(vuelo, { estado: 'reservado' })
      setPaso(1)
    } else if (status === 404 && data?.errors?.usuario_id) {
      notifications.show({ color: 'red', title: 'Tu sesión venció', message: 'Ingresá de nuevo.' })
      sesionVencida()
    } else if (status === 404) {
      setCerrado(true)
    }
  }

  async function comprar() {
    setCargando(true)
    setFaltantes([])
    const { status, data } = await llamarApi(
      'POST',
      `/vuelos/${vuelo.vuelo_id}/reservas/${sesion.usuario_id}/compra`,
      pedido,
    )
    setCargando(false)

    if (status === 201) {
      guardarViaje(vuelo, { estado: 'comprado', asientos: data.asientos })
      setAsientosComprados(data.asientos)
      setPaso(2)
    } else if (status === 409 && data.errors.tipos_sin_lugar) {
      // El caso del usuario A: alguien compró antes. La reserva sigue, puede elegir de nuevo.
      setFaltantes(data.errors.tipos_sin_lugar)
      const { status: estado, data: vueloActual } = await llamarApi('GET', `/vuelos/${vuelo.vuelo_id}`)
      if (estado === 200) setVuelo(vueloActual)
    } else if (status === 409 && data.errors.motivo?.includes('ya compraste')) {
      setPaso(2)
    } else if (status === 409) {
      setPaso(0)
    } else if (status === 404) {
      setCerrado(true)
    }
  }

  function cambiar(tipo, diferencia) {
    setPedido((anterior) => ({ ...anterior, [tipo]: Math.max(0, anterior[tipo] + diferencia) }))
  }

  const finalizado = (cerrado || restante <= 0) && paso < 2

  return (
    <Container size="md" pt="xl">
      <Button variant="subtle" onClick={volver} mb="md" px={0}>← Volver a las ofertas</Button>

      <ResumenVuelo vuelo={vuelo} restante={restante} finalizado={finalizado} />

      {finalizado ? (
        <Alert color="gray" mt="lg" title="La oferta terminó">
          Este vuelo ya no está a la venta: se agotaron los asientos o venció el tiempo de oferta.
          {paso === 1 && ' Tu reserva se canceló y te avisamos por mail.'}
        </Alert>
      ) : (
        <Card withBorder padding="xl" mt="lg">
          <Stepper active={paso} allowNextStepsSelect={false} mb="xl">
            <Stepper.Step label="Reservá" description="Asegurá tu lugar en la fila" />
            <Stepper.Step label="Elegí tus asientos" description="Y confirmá la compra" />
            <Stepper.Step label="Listo" description="Pasaje confirmado" />
          </Stepper>

          {paso === 0 && (
            <Stack align="center" ta="center" gap="sm">
              <Text>
                Reservar no te asigna un asiento: te anota en este vuelo. Después elegís los asientos,
                y la compra se confirma cuando el sistema verifica que siguen libres.
              </Text>
              <Text size="sm" c="dimmed">
                Ojo: hay más gente reservando que lugares. El que primero elige, primero compra.
              </Text>
              <Button size="lg" onClick={reservar} loading={cargando} mt="sm">
                Reservar este vuelo
              </Button>
            </Stack>
          )}

          {paso === 1 && (
            <Stack>
              <Text c="dimmed" size="sm">
                Quedan {totalDisponibles} asiento{totalDisponibles === 1 ? '' : 's'}. Podés combinar tipos (por
                ejemplo, 2 ventanas y 1 pasillo).
              </Text>

              {faltantes.length > 0 && (
                <Alert color="orange" title="Esos asientos ya no están disponibles">
                  Alguien los compró antes que vos ({faltantes.map((tipo) => NOMBRE_TIPO[tipo]).join(', ')}).
                  Tu reserva sigue activa: elegí otros.
                </Alert>
              )}

              <SimpleGrid cols={{ base: 1, sm: 2 }}>
                {['ventana', 'pasillo', 'centro', 'cualquiera'].map((tipo) => {
                  const libres = tipo === 'cualquiera' ? totalDisponibles : disponibles[tipo]
                  const agotado = libres === 0
                  return (
                    <Card
                      key={tipo}
                      withBorder
                      padding="md"
                      bg={pedido[tipo] > 0 ? 'indigo.0' : undefined}
                      style={{ borderColor: pedido[tipo] > 0 ? 'var(--mantine-color-indigo-4)' : undefined }}
                    >
                      <Group justify="space-between" wrap="nowrap">
                        <Group gap="sm" wrap="nowrap">
                          <ThemeIcon variant="light" size="lg" color={agotado ? 'gray' : 'indigo'}>
                            <IconoAsiento />
                          </ThemeIcon>
                          <div>
                            <Text fw={600}>{NOMBRE_TIPO[tipo]}</Text>
                            <Text size="xs" c="dimmed">{DESCRIPCION_TIPO[tipo]}</Text>
                            <Text size="xs" c={agotado ? 'red' : 'teal'} fw={500}>
                              {agotado ? 'Agotado' : `${libres} libre${libres === 1 ? '' : 's'}`}
                            </Text>
                          </div>
                        </Group>
                        <Group gap={6} wrap="nowrap">
                          <ActionIcon variant="default" onClick={() => cambiar(tipo, -1)} disabled={pedido[tipo] === 0}>
                            −
                          </ActionIcon>
                          <Text w={20} ta="center" fw={600}>{pedido[tipo]}</Text>
                          <ActionIcon variant="default" onClick={() => cambiar(tipo, 1)} disabled={agotado}>
                            +
                          </ActionIcon>
                        </Group>
                      </Group>
                    </Card>
                  )
                })}
              </SimpleGrid>

              <Group justify="space-between" mt="md">
                <Text fw={500}>
                  {totalPedido === 0 ? 'Elegí al menos un asiento' : `${totalPedido} asiento${totalPedido === 1 ? '' : 's'}`}
                </Text>
                <Button size="lg" color="teal" onClick={comprar} loading={cargando} disabled={totalPedido === 0}>
                  Confirmar compra
                </Button>
              </Group>
            </Stack>
          )}

          {paso === 2 && (
            <Stack align="center" ta="center">
              <ThemeIcon color="teal" size={64} radius="xl">
                <Text size="32px" c="white">✓</Text>
              </ThemeIcon>
              <Title order={3}>¡Compra confirmada!</Title>
              {asientosComprados && (
                <Group gap="xs">
                  {['ventana', 'pasillo', 'centro']
                    .filter((tipo) => asientosComprados[tipo] > 0)
                    .map((tipo) => (
                      <Text key={tipo} fw={500}>
                        {asientosComprados[tipo]} × {NOMBRE_TIPO[tipo]}
                      </Text>
                    ))}
                </Group>
              )}
              <Text c="dimmed">Te mandamos el detalle a {sesion.mail_usuario}.</Text>
              <Group>
                <Button variant="default" onClick={volver}>Ver más ofertas</Button>
                <Button onClick={irAMisViajes}>Ir a mis viajes</Button>
              </Group>
            </Stack>
          )}
        </Card>
      )}
    </Container>
  )
}

function ResumenVuelo({ vuelo, restante, finalizado }) {
  return (
    <Card withBorder padding="lg" style={{ background: 'linear-gradient(120deg, #edf2ff, #ffffff)' }}>
      <Group justify="space-between" align="flex-start">
        <div>
          <Text size="sm" c="dimmed">Vuelo {vuelo.vuelo_nombre} · {vuelo.vuelo_avion}</Text>
          <Title order={2}>
            {vuelo.vuelo_origen} → {vuelo.vuelo_destino}
          </Title>
          <Text>
            Sale el {fechaCorta(vuelo.vuelo_fecha_salida)} a las {horaCorta(vuelo.vuelo_hora_salida)} · llega el{' '}
            {fechaCorta(vuelo.vuelo_fecha_llegada)} a las {horaCorta(vuelo.vuelo_hora_llegada)}
          </Text>
        </div>
        {!finalizado && (
          <Stack gap={0} align="flex-end">
            <Text size="xs" c="dimmed">La oferta termina en</Text>
            <Text size="xl" fw={700} c="red">{cuentaRegresiva(restante)}</Text>
          </Stack>
        )}
      </Group>
    </Card>
  )
}

function IconoAsiento() {
  return (
    <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      <path d="M7 3a2 2 0 0 0-2 2v8a3 3 0 0 0 3 3h7v4h2v-4a2 2 0 0 0-2-2H8a1 1 0 0 1-1-1V5a2 2 0 0 0-2-2zm-2 13v4h2v-3z" />
    </svg>
  )
}
