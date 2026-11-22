defmodule AlwaysThursday.EnvioMailTest do
  # El mail sale de un Task, no de este proceso. El modo global de Swoosh manda
  # el {:email, mail} acá. Con eso, este caso no puede ser async: true.
  # En modo global también llegan mails de Tasks que dejaron otros tests, por eso
  # cada assert filtra por el mail del usuario de este test (que es único).
  use ExUnit.Case, async: false

  alias AlwaysThursday.HordeInteresVueloSupervisor
  alias AlwaysThursday.Usuario.Usuario
  alias AlwaysThursday.HordeUsuarioSupervisor

  @asunto "Apareció un vuelo que coincide con tu interés"

  setup do
    Swoosh.TestAssertions.set_swoosh_global()

    numero_unico = System.unique_integer([:positive])

    {:ok, usuario_id} =
      HordeUsuarioSupervisor.start_usuario("usuario-#{numero_unico}@test.local")

    %{
      numero_unico: numero_unico,
      usuario_id: usuario_id,
      mail_usuario: "usuario-#{numero_unico}@test.local",
      origen: "ORI#{numero_unico}",
      destino: "DES#{numero_unico}"
    }
  end

  defp crear_vuelo(contexto, fecha_salida, destino \\ nil) do
    destino_del_vuelo =
      if destino == nil do
        contexto.destino
      else
        destino
      end

    {:ok, vuelo_id} =
      AlwaysThursday.HordeVueloSupervisor.start_vuelo(%{
        vuelo_nombre: "AT#{contexto.numero_unico}",
        vuelo_avion: "A320",
        vuelo_origen: contexto.origen,
        vuelo_destino: destino_del_vuelo,
        vuelo_fecha_salida: fecha_salida,
        vuelo_fecha_llegada: fecha_salida,
        vuelo_hora_salida: ~T[10:00:00],
        vuelo_hora_llegada: ~T[22:00:00],
        vuelo_asiento_ventana: 10,
        vuelo_asiento_pasillo: 10,
        vuelo_asiento_centro: 10,
        vuelo_tiempo_oferta_minutos: 30
      })

    {:ok, vuelo} = AlwaysThursday.obtener_vuelo(vuelo_id)
    vuelo
  end

  defp crear_interes(contexto, fecha, mes) do
    {:ok, pid_interes} =
      HordeInteresVueloSupervisor.start_interes_vuelo(%{
        interes_vuelo_id:
          "interes-#{contexto.numero_unico}-#{System.unique_integer([:positive])}",
        usuario_id: contexto.usuario_id,
        fecha_interes: fecha,
        mes_interes: mes,
        lugar_origen: contexto.origen,
        lugar_destino: contexto.destino
      })

    sincronizar(pid_interes)
    pid_interes
  end

  defp sincronizar(pid) do
    :sys.get_state(pid)
  end

  defp cuerpo_esperado(contexto) do
    Enum.join(
      [
        "Origen: #{contexto.origen}",
        "Destino: #{contexto.destino}",
        "Fecha de salida: 2026-03-15",
        "Hora de salida: 10:00:00",
        "Vuelo: AT#{contexto.numero_unico}"
      ],
      "\n"
    )
  end

  test "un vuelo que no coincide no manda mail", contexto do
    interes = crear_interes(contexto, ~D[2026-03-15], {2026, 3})
    crear_vuelo(contexto, ~D[2026-03-16])
    sincronizar(interes)

    mail_usuario = contexto.mail_usuario
    refute_received {:email, %{to: [{"", ^mail_usuario}]}}
  end

  test "un vuelo que coincide manda el mail y queda en vuelos_coincidentes", contexto do
    interes = crear_interes(contexto, nil, {2026, 3})
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])
    sincronizar(interes)

    mail_usuario = contexto.mail_usuario
    assert_receive {:email, %{to: [{"", ^mail_usuario}]} = mail}, 1000

    assert mail.subject == @asunto
    assert mail.text_body == cuerpo_esperado(contexto)
    assert mail.from == {"", "test@always-thursday.local"}

    vuelos_coincidentes = Usuario.obtener_vuelos_coincidentes(contexto.usuario_id)

    assert Enum.map(vuelos_coincidentes, fn vuelo_coincidente ->
             vuelo_coincidente.vuelo_id
           end) == [vuelo.vuelo_id]
  end
end
