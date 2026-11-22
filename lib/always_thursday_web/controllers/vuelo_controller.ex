defmodule AlwaysThursdayWeb.VueloController do
  @moduledoc """
  Endpoints de vuelos:

    * `POST /api/vuelos` crea un vuelo. Responde 201 con el vuelo creado, o 400 con todos los errores.
    * `GET /api/vuelos/:vuelo_id` devuelve un vuelo. Si no existe (o ya cerró), 404.

  Si el sistema no puede atender el pedido (sin mayoría de nodos, o el vuelo se está
  restaurando), 503.

  Valida todo antes de llamar a la fachada, para que nada inválido llegue al sistema.
  """
  use Phoenix.Controller, formats: [:json]

  # POST /api/vuelos
  def crear(conn, parametros) do
    case validar_vuelo(parametros) do
      {:ok, datos_vuelo} ->
        case AlwaysThursday.crear_vuelo(datos_vuelo) do
          {:ok, vuelo_id} ->
            case AlwaysThursday.obtener_vuelo(vuelo_id) do
              {:ok, vuelo_creado} ->
                conn_con_estado = put_status(conn, 201)
                json(conn_con_estado, vuelo_a_json(vuelo_creado))

              {:error, :no_disponible} ->
                responder_no_disponible(conn)
            end

          {:error, :no_disponible} ->
            responder_no_disponible(conn)
        end

      {:error, errores} ->
        conn_con_estado = put_status(conn, 400)
        json(conn_con_estado, %{errors: errores})
    end
  end

  # GET /api/vuelos/:vuelo_id
  def obtener(conn, %{"vuelo_id" => vuelo_id}) do
    case AlwaysThursday.obtener_vuelo(vuelo_id) do
      {:ok, vuelo} ->
        json(conn, vuelo_a_json(vuelo))

      {:error, :vuelo_inexistente} ->
        conn_con_estado = put_status(conn, 404)
        json(conn_con_estado, %{errors: %{vuelo_id: "no existe"}})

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
  # Cada leer_* devuelve {valor, errores}: el valor leído (o nil si estaba mal) y el mapa de
  # errores, con el error de ese campo agregado si lo hubo. Así se juntan todos los errores en vez
  # de cortar en el primero.
  # ---------------------------------------------------------------------------------------------

  defp validar_vuelo(parametros) do
    errores = %{}

    {nombre, errores} = leer_texto(parametros, "vuelo_nombre", errores)
    {avion, errores} = leer_texto(parametros, "vuelo_avion", errores)
    {origen, errores} = leer_texto(parametros, "vuelo_origen", errores)
    {destino, errores} = leer_texto(parametros, "vuelo_destino", errores)
    {fecha_salida, errores} = leer_fecha(parametros, "vuelo_fecha_salida", errores)
    {fecha_llegada, errores} = leer_fecha(parametros, "vuelo_fecha_llegada", errores)
    {hora_salida, errores} = leer_hora(parametros, "vuelo_hora_salida", errores)
    {hora_llegada, errores} = leer_hora(parametros, "vuelo_hora_llegada", errores)
    {asientos_ventana, errores} = leer_cantidad(parametros, "vuelo_asiento_ventana", errores)
    {asientos_pasillo, errores} = leer_cantidad(parametros, "vuelo_asiento_pasillo", errores)
    {asientos_centro, errores} = leer_cantidad(parametros, "vuelo_asiento_centro", errores)

    {tiempo_oferta_minutos, errores} =
      leer_minutos_oferta(parametros, "vuelo_tiempo_oferta_minutos", errores)

    # Reglas de negocio: solo se revisan si los campos que usan se pudieron leer.
    errores = validar_origen_distinto_de_destino(origen, destino, errores)

    errores =
      validar_llegada_posterior_a_salida(
        fecha_salida,
        hora_salida,
        fecha_llegada,
        hora_llegada,
        errores
      )

    if map_size(errores) == 0 do
      datos_vuelo = %{
        vuelo_nombre: nombre,
        vuelo_avion: avion,
        vuelo_origen: origen,
        vuelo_destino: destino,
        vuelo_fecha_salida: fecha_salida,
        vuelo_fecha_llegada: fecha_llegada,
        vuelo_hora_salida: hora_salida,
        vuelo_hora_llegada: hora_llegada,
        vuelo_asiento_ventana: asientos_ventana,
        vuelo_asiento_pasillo: asientos_pasillo,
        vuelo_asiento_centro: asientos_centro,
        vuelo_tiempo_oferta_minutos: tiempo_oferta_minutos
      }

      {:ok, datos_vuelo}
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

  defp leer_fecha(parametros, nombre_campo, errores) do
    mensaje_formato = "tiene que ser una fecha con formato AAAA-MM-DD"

    case Map.fetch(parametros, nombre_campo) do
      {:ok, valor} when is_binary(valor) ->
        case Date.from_iso8601(valor) do
          {:ok, fecha} -> {fecha, errores}
          {:error, _motivo} -> {nil, Map.put(errores, nombre_campo, mensaje_formato)}
        end

      {:ok, _valor_que_no_es_texto} ->
        {nil, Map.put(errores, nombre_campo, mensaje_formato)}

      :error ->
        {nil, Map.put(errores, nombre_campo, "es obligatorio")}
    end
  end

  defp leer_hora(parametros, nombre_campo, errores) do
    mensaje_formato = "tiene que ser una hora con formato HH:MM:SS"

    case Map.fetch(parametros, nombre_campo) do
      {:ok, valor} when is_binary(valor) ->
        case Time.from_iso8601(valor) do
          {:ok, hora} -> {hora, errores}
          {:error, _motivo} -> {nil, Map.put(errores, nombre_campo, mensaje_formato)}
        end

      {:ok, _valor_que_no_es_texto} ->
        {nil, Map.put(errores, nombre_campo, mensaje_formato)}

      :error ->
        {nil, Map.put(errores, nombre_campo, "es obligatorio")}
    end
  end

  defp leer_cantidad(parametros, nombre_campo, errores) do
    case Map.fetch(parametros, nombre_campo) do
      {:ok, valor} ->
        if is_integer(valor) and valor >= 0 do
          {valor, errores}
        else
          {nil,
           Map.put(errores, nombre_campo, "tiene que ser un número entero mayor o igual a 0")}
        end

      :error ->
        {nil, Map.put(errores, nombre_campo, "es obligatorio")}
    end
  end

  defp leer_minutos_oferta(parametros, nombre_campo, errores) do
    case Map.fetch(parametros, nombre_campo) do
      {:ok, valor} ->
        if is_integer(valor) and valor >= 1 do
          {valor, errores}
        else
          {nil,
           Map.put(errores, nombre_campo, "tiene que ser un número entero mayor o igual a 1")}
        end

      :error ->
        {nil, Map.put(errores, nombre_campo, "es obligatorio")}
    end
  end

  defp validar_origen_distinto_de_destino(origen, destino, errores) do
    if origen != nil and destino != nil and origen == destino do
      Map.put(errores, "vuelo_destino", "tiene que ser distinto de vuelo_origen")
    else
      errores
    end
  end

  # No tiene en cuenta husos horarios: compara las horas tal como vienen.
  defp validar_llegada_posterior_a_salida(
         fecha_salida,
         hora_salida,
         fecha_llegada,
         hora_llegada,
         errores
       ) do
    falta_algun_dato =
      fecha_salida == nil or hora_salida == nil or fecha_llegada == nil or hora_llegada == nil

    if falta_algun_dato do
      errores
    else
      momento_salida = NaiveDateTime.new!(fecha_salida, hora_salida)
      momento_llegada = NaiveDateTime.new!(fecha_llegada, hora_llegada)

      if NaiveDateTime.compare(momento_llegada, momento_salida) == :gt do
        errores
      else
        Map.put(errores, "vuelo_fecha_llegada", "la llegada tiene que ser posterior a la salida")
      end
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Respuesta
  # ---------------------------------------------------------------------------------------------

  # Pasa fechas y horas a texto ISO. Está duplicada en UsuarioController (vuelos coincidentes).
  # Los vuelo_asiento_* son los asientos disponibles.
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
