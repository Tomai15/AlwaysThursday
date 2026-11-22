defmodule AlwaysThursdayWeb.UsuarioController do
  @moduledoc """
  Endpoints de usuarios:

    * `POST /api/usuarios` crea un usuario con su `mail_usuario`. Responde 201 con su id, o 400
      si el mail falta o no es un texto.
    * `POST /api/usuarios/:usuario_id/intereses` agrega un interés. Responde 201 con el interés
      creado, o 400 con todos los errores.
    * `GET /api/usuarios/:usuario_id/vuelos_coincidentes` devuelve la lista de vuelos coincidentes.

  Si el usuario no existe, 500 (let it crash). Si el sistema no puede atender el pedido (sin
  mayoría de nodos, o el usuario se está restaurando), 503.
  """
  use Phoenix.Controller, formats: [:json]

  # POST /api/usuarios
  def crear(conn, parametros) do
    case validar_usuario(parametros) do
      {:ok, mail_usuario} ->
        case AlwaysThursday.crear_usuario(mail_usuario) do
          {:ok, usuario_id} ->
            conn_con_estado = put_status(conn, 201)
            json(conn_con_estado, %{usuario_id: usuario_id})

          {:error, :no_disponible} ->
            responder_no_disponible(conn)
        end

      {:error, errores} ->
        conn_con_estado = put_status(conn, 400)
        json(conn_con_estado, %{errors: errores})
    end
  end

  # POST /api/usuarios/:usuario_id/intereses
  def agregar_interes(conn, parametros) do
    usuario_id = parametros["usuario_id"]

    case validar_interes(parametros) do
      {:ok, datos_interes} ->
        case AlwaysThursday.agregar_interes(usuario_id, datos_interes) do
          {:ok, interes_vuelo_id} ->
            interes_creado = %{
              interes_vuelo_id: interes_vuelo_id,
              usuario_id: usuario_id,
              lugar_origen: datos_interes.lugar_origen,
              lugar_destino: datos_interes.lugar_destino,
              fecha_interes: fecha_a_texto(datos_interes.fecha_interes),
              mes_interes: mes_a_texto(datos_interes.mes_interes)
            }

            conn_con_estado = put_status(conn, 201)
            json(conn_con_estado, interes_creado)

          {:error, :no_disponible} ->
            responder_no_disponible(conn)
        end

      {:error, errores} ->
        conn_con_estado = put_status(conn, 400)
        json(conn_con_estado, %{errors: errores})
    end
  end

  # GET /api/usuarios/:usuario_id/vuelos_coincidentes
  def obtener_vuelos_coincidentes(conn, %{"usuario_id" => usuario_id}) do
    case AlwaysThursday.obtener_vuelos_coincidentes(usuario_id) do
      {:ok, vuelos} ->
        vuelos_en_json =
          Enum.map(vuelos, fn vuelo ->
            vuelo_a_json(vuelo)
          end)

        json(conn, vuelos_en_json)

      {:error, :no_disponible} ->
        responder_no_disponible(conn)
    end
  end

  # Sin mayoría, restaurando o cerrando: el sistema no puede atender el pedido ahora.
  defp responder_no_disponible(conn) do
    conn_con_estado = put_status(conn, 503)
    json(conn_con_estado, %{errors: %{motivo: "no disponible, reintentá más tarde"}})
  end

  # ---------------------------------------------------------------------------------------------
  # Validación
  #
  # Igual que en VueloController: cada leer_* devuelve {valor, errores} para juntar todos los
  # errores en vez de cortar en el primero.
  # ---------------------------------------------------------------------------------------------

  defp validar_usuario(parametros) do
    errores = %{}

    {mail_usuario, errores} = leer_texto(parametros, "mail_usuario", errores)

    if map_size(errores) == 0 do
      {:ok, mail_usuario}
    else
      {:error, errores}
    end
  end

  defp validar_interes(parametros) do
    errores = %{}

    {origen, errores} = leer_texto(parametros, "lugar_origen", errores)
    {destino, errores} = leer_texto(parametros, "lugar_destino", errores)
    {fecha, errores} = leer_fecha_opcional(parametros, "fecha_interes", errores)
    {mes, errores} = leer_mes_opcional(parametros, "mes_interes", errores)

    # Reglas de negocio
    errores = validar_origen_distinto_de_destino(origen, destino, errores)
    errores = validar_fecha_o_mes_presente(parametros, errores)
    errores = validar_fecha_dentro_del_mes(fecha, mes, errores)

    if map_size(errores) == 0 do
      datos_interes = %{
        lugar_origen: origen,
        lugar_destino: destino,
        fecha_interes: fecha,
        mes_interes: mes
      }

      {:ok, datos_interes}
    else
      {:error, errores}
    end
  end

  defp leer_texto(parametros, nombre_campo, errores) do
    case Map.fetch(parametros, nombre_campo) do
      {:ok, valor} ->
        if is_binary(valor) and String.trim(valor) != "" do
          {valor, errores}
        else
          {nil, Map.put(errores, nombre_campo, "tiene que ser un texto no vacío")}
        end

      :error ->
        {nil, Map.put(errores, nombre_campo, "es obligatorio")}
    end
  end

  # Si el campo no viene o viene null, devuelve nil sin error.
  defp leer_fecha_opcional(parametros, nombre_campo, errores) do
    mensaje_formato = "tiene que ser una fecha con formato AAAA-MM-DD"
    valor = Map.get(parametros, nombre_campo)

    cond do
      valor == nil ->
        {nil, errores}

      is_binary(valor) ->
        case Date.from_iso8601(valor) do
          {:ok, fecha} -> {fecha, errores}
          {:error, _motivo} -> {nil, Map.put(errores, nombre_campo, mensaje_formato)}
        end

      true ->
        {nil, Map.put(errores, nombre_campo, mensaje_formato)}
    end
  end

  # Lee "AAAA-MM" y devuelve la tupla {anio, mes}. Si no viene o viene null, devuelve nil sin error.
  defp leer_mes_opcional(parametros, nombre_campo, errores) do
    mensaje_formato = "tiene que ser un mes con formato AAAA-MM"
    valor = Map.get(parametros, nombre_campo)

    cond do
      valor == nil ->
        {nil, errores}

      is_binary(valor) ->
        # Truco: "2026-03" + "-01" = "2026-03-01", y Date.from_iso8601 valida año y mes.
        case Date.from_iso8601(valor <> "-01") do
          {:ok, primer_dia_del_mes} ->
            {{primer_dia_del_mes.year, primer_dia_del_mes.month}, errores}

          {:error, _motivo} ->
            {nil, Map.put(errores, nombre_campo, mensaje_formato)}
        end

      true ->
        {nil, Map.put(errores, nombre_campo, mensaje_formato)}
    end
  end

  defp validar_origen_distinto_de_destino(origen, destino, errores) do
    if origen != nil and destino != nil and origen == destino do
      Map.put(errores, "lugar_destino", "tiene que ser distinto de lugar_origen")
    else
      errores
    end
  end

  # Mira los parámetros crudos: si mandaron una fecha mal escrita, ya hay error de formato.
  defp validar_fecha_o_mes_presente(parametros, errores) do
    falta_fecha = Map.get(parametros, "fecha_interes") == nil
    falta_mes = Map.get(parametros, "mes_interes") == nil

    if falta_fecha and falta_mes do
      Map.put(errores, "fecha_interes", "hay que mandar fecha_interes, mes_interes o ambos")
    else
      errores
    end
  end

  # Si vienen ambos tienen que coincidir ambos (regla de coincidencia), así que una fecha fuera
  # del mes haría que el interés no reciba nunca ningún vuelo.
  defp validar_fecha_dentro_del_mes(fecha, mes, errores) do
    if fecha != nil and mes != nil and {fecha.year, fecha.month} != mes do
      Map.put(errores, "mes_interes", "la fecha_interes tiene que caer dentro de este mes")
    else
      errores
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Respuesta
  # ---------------------------------------------------------------------------------------------

  defp fecha_a_texto(nil), do: nil
  defp fecha_a_texto(fecha), do: Date.to_iso8601(fecha)

  defp mes_a_texto(nil), do: nil

  defp mes_a_texto({anio, mes}) do
    mes_con_dos_digitos = String.pad_leading(Integer.to_string(mes), 2, "0")
    "#{anio}-#{mes_con_dos_digitos}"
  end

  # Pasa fechas y horas a texto ISO. Está duplicada en VueloController.
  defp vuelo_a_json(vuelo) do
    %{
      vuelo_id: vuelo.vuelo_id,
      vuelo_nombre: vuelo.vuelo_nombre,
      vuelo_avion: vuelo.vuelo_avion,
      vuelo_origen: vuelo.vuelo_origen,
      vuelo_destino: vuelo.vuelo_destino,
      vuelo_fecha_salida: Date.to_iso8601(vuelo.vuelo_fecha_salida),
      vuelo_fecha_llegada: Date.to_iso8601(vuelo.vuelo_fecha_llegada),
      vuelo_hora_salida: Time.to_iso8601(vuelo.vuelo_hora_salida),
      vuelo_hora_llegada: Time.to_iso8601(vuelo.vuelo_hora_llegada),
      vuelo_asiento_ventana: vuelo.vuelo_asiento_ventana,
      vuelo_asiento_pasillo: vuelo.vuelo_asiento_pasillo,
      vuelo_asiento_centro: vuelo.vuelo_asiento_centro,
      vuelo_tiempo_oferta_minutos: vuelo.vuelo_tiempo_oferta_minutos,
      vuelo_fin_oferta: DateTime.to_iso8601(vuelo.vuelo_fin_oferta)
    }
  end
end
