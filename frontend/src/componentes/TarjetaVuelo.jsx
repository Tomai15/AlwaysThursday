import { Badge, Button, Card, Divider, Group, Stack, Text, ThemeIcon } from '@mantine/core'
import { useAhora } from '../estado.js'
import { asientosLibres, cuentaRegresiva, fechaCorta, horaCorta } from '../formato.js'

function IconoAvion() {
  return (
    <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      <path d="M21 16v-2l-8-5V3.5a1.5 1.5 0 0 0-3 0V9l-8 5v2l8-2.5V19l-2 1.5V22l3.5-1 3.5 1v-1.5L13 19v-5.5z" />
    </svg>
  )
}

// cerrado: el vuelo ya no existe en el backend (venció la oferta o se vendió todo).
export default function TarjetaVuelo({ vuelo, cerrado, accion }) {
  const ahora = useAhora()
  const restante = new Date(vuelo.vuelo_fin_oferta).getTime() - ahora
  const libres = asientosLibres(vuelo)
  const terminado = cerrado || restante <= 0

  return (
    <Card withBorder shadow="sm" padding="lg" opacity={terminado ? 0.6 : 1}>
      <Group justify="space-between" mb="xs">
        <Group gap="xs">
          <ThemeIcon variant="light" radius="xl">
            <IconoAvion />
          </ThemeIcon>
          <Text fw={600}>{vuelo.vuelo_nombre}</Text>
          <Text size="sm" c="dimmed">{vuelo.vuelo_avion}</Text>
        </Group>
        {terminado ? (
          <Badge color="gray" variant="light">Oferta finalizada</Badge>
        ) : (
          <Badge color="red" variant="light">Termina en {cuentaRegresiva(restante)}</Badge>
        )}
      </Group>

      <Group justify="space-between" align="center" wrap="nowrap" my="md">
        <Stack gap={0}>
          <Text size="xl" fw={700}>{vuelo.vuelo_origen}</Text>
          <Text size="sm">{horaCorta(vuelo.vuelo_hora_salida)}</Text>
          <Text size="xs" c="dimmed">{fechaCorta(vuelo.vuelo_fecha_salida)}</Text>
        </Stack>
        <Divider style={{ flex: 1 }} mx="md" label="✈" labelPosition="center" />
        <Stack gap={0} align="flex-end">
          <Text size="xl" fw={700}>{vuelo.vuelo_destino}</Text>
          <Text size="sm">{horaCorta(vuelo.vuelo_hora_llegada)}</Text>
          <Text size="xs" c="dimmed">{fechaCorta(vuelo.vuelo_fecha_llegada)}</Text>
        </Stack>
      </Group>

      <Group justify="space-between">
        <Text size="sm" c={libres > 0 && !terminado ? 'teal' : 'dimmed'} fw={500}>
          {terminado ? 'Ya no se puede comprar' : `${libres} asiento${libres === 1 ? '' : 's'} disponible${libres === 1 ? '' : 's'}`}
        </Text>
        {accion && !terminado && (
          <Button onClick={accion.onClick} variant={accion.variant || 'filled'}>
            {accion.texto}
          </Button>
        )}
      </Group>
    </Card>
  )
}
