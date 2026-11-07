import { useEffect, useState } from 'react'
import { Badge, Button, Card, Container, Group, Stack, Text, Title } from '@mantine/core'
import { llamarApi } from '../api.js'
import { NOMBRE_TIPO, fechaCorta, horaCorta } from '../formato.js'

export default function MisViajes({ viajes, irAReservar, irAOfertas }) {
  const lista = Object.values(viajes)
  // vuelo_id -> true si el vuelo sigue a la venta
  const [abiertos, setAbiertos] = useState({})

  // Una reserva sin compra queda cancelada cuando el vuelo cierra (el vuelo deja de existir).
  useEffect(() => {
    let activo = true
    async function consultar() {
      const pendientes = Object.values(viajes).filter((viaje) => viaje.estado === 'reservado')
      const resultados = await Promise.all(
        pendientes.map((viaje) => llamarApi('GET', `/vuelos/${viaje.vuelo.vuelo_id}`)),
      )
      if (!activo) return
      const estado = {}
      pendientes.forEach((viaje, indice) => {
        estado[viaje.vuelo.vuelo_id] = resultados[indice].status === 200
      })
      setAbiertos(estado)
    }
    consultar()
    const intervalo = setInterval(consultar, 4000)
    return () => {
      activo = false
      clearInterval(intervalo)
    }
  }, [viajes])

  return (
    <Container size="md" pt="xl">
      <Title order={2} mb="lg">Mis viajes</Title>

      {lista.length === 0 ? (
        <Card withBorder padding="xl">
          <Stack align="center">
            <Text c="dimmed">Todavía no reservaste ningún vuelo.</Text>
            <Button onClick={irAOfertas}>Ver ofertas</Button>
          </Stack>
        </Card>
      ) : (
        <Stack>
          {lista.map(({ vuelo, estado, asientos }) => {
            const abierto = abiertos[vuelo.vuelo_id]
            let etiqueta = <Badge color="teal">Pasaje confirmado</Badge>
            if (estado === 'reservado' && abierto === false) {
              etiqueta = <Badge color="gray">Reserva cancelada</Badge>
            } else if (estado === 'reservado') {
              etiqueta = <Badge color="yellow">Reservado · falta elegir asientos</Badge>
            }

            return (
              <Card key={vuelo.vuelo_id} withBorder padding="lg">
                <Group justify="space-between" align="flex-start">
                  <div>
                    <Group gap="xs" mb={4}>
                      <Title order={4}>
                        {vuelo.vuelo_origen} → {vuelo.vuelo_destino}
                      </Title>
                      {etiqueta}
                    </Group>
                    <Text size="sm">
                      {vuelo.vuelo_nombre} · {fechaCorta(vuelo.vuelo_fecha_salida)} ·{' '}
                      {horaCorta(vuelo.vuelo_hora_salida)}
                    </Text>
                    {estado === 'comprado' && asientos && (
                      <Text size="sm" c="dimmed">
                        Asientos:{' '}
                        {['ventana', 'pasillo', 'centro']
                          .filter((tipo) => asientos[tipo] > 0)
                          .map((tipo) => `${asientos[tipo]} ${NOMBRE_TIPO[tipo].toLowerCase()}`)
                          .join(', ')}
                      </Text>
                    )}
                    {estado === 'reservado' && abierto === false && (
                      <Text size="sm" c="dimmed">
                        El vuelo cerró antes de que eligieras asientos. Te avisamos por mail.
                      </Text>
                    )}
                  </div>
                  {estado === 'reservado' && abierto && (
                    <Button onClick={() => irAReservar(vuelo)}>Elegir asientos</Button>
                  )}
                </Group>
              </Card>
            )
          })}
        </Stack>
      )}
    </Container>
  )
}
