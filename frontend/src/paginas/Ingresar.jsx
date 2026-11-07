import { useState } from 'react'
import { Box, Button, Card, Container, Stack, Text, TextInput, Title } from '@mantine/core'
import { llamarApi } from '../api.js'

export default function Ingresar({ onIngresar }) {
  const [mail, setMail] = useState('')
  const [error, setError] = useState(null)
  const [cargando, setCargando] = useState(false)

  async function ingresar(evento) {
    evento.preventDefault()
    setCargando(true)
    setError(null)
    const { status, data } = await llamarApi('POST', '/usuarios', { mail_usuario: mail.trim() })
    setCargando(false)
    if (status === 201) {
      onIngresar({ usuario_id: data.usuario_id, mail_usuario: mail.trim() })
    } else if (status === 400) {
      setError('Ingresá un mail válido.')
    } else {
      setError('No pudimos conectarnos. Probá de nuevo en un rato.')
    }
  }

  return (
    <Box
      style={{
        background: 'linear-gradient(160deg, #3b5bdb 0%, #748ffc 55%, #f8f9fa 55%)',
        minHeight: 'calc(100vh - 64px)',
      }}
      py={60}
    >
      <Container size="sm">
        <Stack gap="xs" mb="xl" c="white" ta="center">
          <Title order={1} size={44}>Ofertas de vuelos por tiempo limitado</Title>
          <Text size="lg">
            Creá una alerta, te avisamos apenas una aerolínea publica un vuelo que te sirve, y
            reservá antes que nadie.
          </Text>
        </Stack>

        <Card shadow="lg" padding="xl" maw={440} mx="auto" component="form" onSubmit={ingresar}>
          <Title order={3} mb={4}>Ingresá</Title>
          <Text size="sm" c="dimmed" mb="md">
            Usamos tu mail para avisarte de las ofertas y mandarte tus pasajes.
          </Text>
          <TextInput
            type="email"
            placeholder="tu-mail@gmail.com"
            value={mail}
            onChange={(e) => setMail(e.currentTarget.value)}
            error={error}
            size="md"
            required
            data-lpignore="true"
            data-1p-ignore
            autoComplete="off"
          />
          <Button type="submit" fullWidth size="md" mt="md" loading={cargando}>
            Continuar
          </Button>
        </Card>
      </Container>
    </Box>
  )
}
