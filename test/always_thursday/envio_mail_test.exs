defmodule AlwaysThursday.EnvioMailTest do
  # El mail sale de un Task, no de este proceso. El modo global de Swoosh manda
  # el {:email, mail} acá. Con eso, este caso no puede ser async: true.
  # En modo global también llegan mails de Tasks que dejaron otros tests, por eso
  # cada assert filtra por el mail del usuario de este test (que es único).
  use ExUnit.Case, async: false

  alias AlwaysThursday.HordeInteresVueloSupervisor
  alias AlwaysThursday.Usuario.Usuario
  alias AlwaysThursday.HordeUsuarioSupervisor
  alias AlwaysThursday.Usuario.UsuarioRespaldo
  alias AlwaysThursday.EnvioMail.Mailer

  defmodule ProveedorControlado do
    use Swoosh.Adapter

    def deliver(mail, config) do
      if mail.to == [{"", config[:destinatario]}] do
        send(config[:proceso_test], {:intento_smtp, self(), mail})

        receive do
          :aceptar_correo -> {:ok, %{}}
        after
          5_000 -> {:error, :prueba_sin_respuesta}
        end
      else
        Swoosh.Adapters.Test.deliver(mail, config)
      end
    end
  end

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

  defp controlar_proveedor(contexto) do
    configuracion_anterior = Application.fetch_env!(:always_thursday, Mailer)
    on_exit(fn -> Application.put_env(:always_thursday, Mailer, configuracion_anterior) end)

    Application.put_env(:always_thursday, Mailer,
      adapter: ProveedorControlado,
      proceso_test: self(),
      destinatario: contexto.mail_usuario
    )
  end

  defp estado_replicado(usuario_id, vuelo_id) do
    [{_nodo, usuario}] = UsuarioRespaldo.leer_copias(usuario_id, 1_000)
    Map.fetch!(usuario.avisos_de_oferta, vuelo_id).estado
  end

  defp aceptar_y_esperar(tarea) do
    referencia = Process.monitor(tarea)
    send(tarea, :aceptar_correo)
    assert_receive {:DOWN, ^referencia, :process, ^tarea, :normal}, 3_000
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

  test "dos alertas superpuestas registran la misma oferta y encargan un solo mail", contexto do
    controlar_proveedor(contexto)
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])
    crear_interes(contexto, nil, {2026, 3})
    assert_receive {:intento_smtp, tarea, mail}, 1_000
    crear_interes(contexto, ~D[2026-03-15], nil)

    assert mail.headers["Resend-Idempotency-Key"] ==
             "oferta/#{contexto.usuario_id}/#{vuelo.vuelo_id}"

    assert [^vuelo] = Usuario.obtener_vuelos_coincidentes(contexto.usuario_id)
    assert estado_replicado(contexto.usuario_id, vuelo.vuelo_id) == :pendiente
    aceptar_y_esperar(tarea)
    assert estado_replicado(contexto.usuario_id, vuelo.vuelo_id) == :aceptado
    assert :ok = Usuario.notificar_vuelo_coincidente(contexto.usuario_id, vuelo)
    refute_receive {:intento_smtp, _, _}, 150
  end

  test "al restaurarse retoma el pendiente con el mismo mail aunque siga viva la tarea original",
       contexto do
    controlar_proveedor(contexto)
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])
    assert :ok = Usuario.notificar_vuelo_coincidente(contexto.usuario_id, vuelo)
    assert_receive {:intento_smtp, tarea_original, mail}, 1_000

    [{usuario_original, _valor}] =
      Horde.Registry.lookup(AlwaysThursday.HordeUsuarioRegistry, contexto.usuario_id)

    Process.exit(usuario_original, :kill)
    assert_receive {:intento_smtp, tarea_recuperada, ^mail}, 4_000
    assert tarea_original != tarea_recuperada
    aceptar_y_esperar(tarea_recuperada)
    aceptar_y_esperar(tarea_original)
    assert estado_replicado(contexto.usuario_id, vuelo.vuelo_id) == :aceptado
    assert [^vuelo] = Usuario.obtener_vuelos_coincidentes(contexto.usuario_id)
  end

  test "una oferta vencida queda cerrada sin iniciar un intento SMTP", contexto do
    controlar_proveedor(contexto)
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])
    oferta_vencida = %{vuelo | vuelo_fin_oferta: DateTime.add(DateTime.utc_now(), -1, :second)}
    assert :ok = Usuario.notificar_vuelo_coincidente(contexto.usuario_id, oferta_vencida)
    esperar_cierre(contexto.usuario_id, vuelo.vuelo_id, 100)
    refute_received {:intento_smtp, _, _}
  end

  test "un aviso atrasado de un vuelo agotado no manda la oferta", contexto do
    controlar_proveedor(contexto)
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])

    {:ok, comprador_id} =
      HordeUsuarioSupervisor.start_usuario("comprador-#{contexto.numero_unico}@test.local")

    :ok = AlwaysThursday.reservar_vuelo(vuelo.vuelo_id, comprador_id)

    {:ok, _asientos} =
      AlwaysThursday.comprar_asientos(vuelo.vuelo_id, comprador_id, %{
        ventana: 10,
        pasillo: 10,
        centro: 10,
        cualquiera: 0
      })

    # El interés recibió la foto del vuelo con asientos. Acortamos el plazo del aviso
    # para observar el fin de la espera en este test, sin esperar los 30 minutos de la oferta.
    aviso_atrasado = %{vuelo | vuelo_fin_oferta: DateTime.add(DateTime.utc_now(), 1, :second)}
    assert :ok = Usuario.notificar_vuelo_coincidente(contexto.usuario_id, aviso_atrasado)
    esperar_cierre(contexto.usuario_id, vuelo.vuelo_id, 250)
    refute_received {:intento_smtp, _, _}
  end

  defp esperar_cierre(usuario_id, vuelo_id, intentos) do
    cond do
      estado_replicado(usuario_id, vuelo_id) == :oferta_cerrada ->
        :ok

      intentos == 0 ->
        flunk("La oferta vencida sigue pendiente")

      true ->
        Process.sleep(10)
        esperar_cierre(usuario_id, vuelo_id, intentos - 1)
    end
  end

  test "si falta quórum después de aceptar el correo la tarea reintenta solo la confirmación",
       contexto do
    controlar_proveedor(contexto)
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])
    assert :ok = Usuario.notificar_vuelo_coincidente(contexto.usuario_id, vuelo)
    assert_receive {:intento_smtp, tarea, _mail}, 1_000
    referencia = Process.monitor(tarea)
    grupo = {:usuario, contexto.usuario_id}
    [copia] = :pg.get_members(AlwaysThursday.GruposDeCopias, grupo)

    [{usuario, _valor}] =
      Horde.Registry.lookup(AlwaysThursday.HordeUsuarioRegistry, contexto.usuario_id)

    :erlang.trace(usuario, true, [:send])
    :pg.leave(AlwaysThursday.GruposDeCopias, grupo, copia)

    try do
      send(tarea, :aceptar_correo)

      assert_receive {:trace, ^usuario, :send, {_referencia_call, {:error, :no_disponible}},
                      _destino},
                     2_000
    after
      :erlang.trace(usuario, false, [:send])
      :pg.join(AlwaysThursday.GruposDeCopias, grupo, copia)
    end

    assert_receive {:DOWN, ^referencia, :process, ^tarea, :normal}, 3_000
    assert estado_replicado(contexto.usuario_id, vuelo.vuelo_id) == :aceptado
    refute_received {:intento_smtp, _, _}
  end
end
