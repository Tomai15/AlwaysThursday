# Pruebas automatizadas contra el cluster corriendo en Docker.
#
# Uso, desde la raíz del repo y con el cluster levantado (`docker compose up -d --build`):
#
#     elixir scripts/pruebas_cluster.exs
#
# La primera vez descarga la librería Req (hace falta internet). Tarda unos minutos porque mata los
# tres nodos de a uno y espera a que se recuperen.
#
# Qué prueba:
#   1. Flujo completo por la API: usuario, vuelo, reserva, compra y los 409 de repetirlas.
#   2. Sobreventa: 100 usuarios compran a la vez un vuelo con 10 asientos; tienen que venderse
#      exactamente 10.
#   3. Caídas: mata cada nodo de a uno (`docker compose kill`), verifica que el vuelo del flujo
#      sigue respondiendo con su reserva y su compra, y lo vuelve a levantar.
#
# Los usuarios de prueba usan la dirección de prueba de Resend (`delivered@resend.dev`): Resend
# simula la entrega sin rebotes. Cada corrida manda unos 100 mails (las 10 compras y las 90
# reservas canceladas cuando el vuelo se agota), que cuentan para el cupo de la cuenta.
#
# Termina con código de salida 1 si alguna verificación falla.

Mix.install([{:req, "~> 0.5"}])

defmodule PruebasCluster do
  @puertos_por_nodo %{"nodo1" => 4001, "nodo2" => 4002, "nodo3" => 4003}
  @nodos ["nodo1", "nodo2", "nodo3"]
  @mail_de_prueba "delivered@resend.dev"
  @cantidad_compradores 100
  @tiempo_oferta_minutos 1440
  @espera_maxima_ms 60_000
  @intervalo_entre_intentos_ms 1_000
  # Después de levantar un nodo: tiempo para que el sincronizador le recree las copias y Horde le
  # devuelva procesos, antes de matar al siguiente.
  @espera_despues_de_levantar_ms 20_000

  def correr do
    IO.puts("\n== 0. El cluster está completo ==")
    resultados_preparacion = verificar_cluster_completo()

    IO.puts("\n== 1. Flujo completo por la API ==")
    {resultados_flujo, datos_flujo} = probar_flujo_completo()

    IO.puts("\n== 2. Sobreventa: #{@cantidad_compradores} compradores para 10 asientos ==")
    resultados_sobreventa = probar_sobreventa()

    IO.puts("\n== 3. Caídas de nodos, de a uno ==")
    resultados_caidas = probar_caidas(datos_flujo)

    todos_los_resultados =
      resultados_preparacion ++ resultados_flujo ++ resultados_sobreventa ++ resultados_caidas

    cantidad_fallidas = Enum.count(todos_los_resultados, fn resultado -> resultado == false end)
    cantidad_total = length(todos_los_resultados)

    IO.puts(
      "\n== Resultado: #{cantidad_total - cantidad_fallidas} de #{cantidad_total} verificaciones ok =="
    )

    if cantidad_fallidas > 0 do
      System.halt(1)
    end
  end

  # -----------------------------------------------------------------------------------------------
  # 0. Cluster completo
  # -----------------------------------------------------------------------------------------------

  defp verificar_cluster_completo do
    todos_disponibles =
      esperar_hasta(fn -> cantidad_nodos_disponibles(4001) == 3 end)

    [verificar("los 3 nodos responden en /api/monitoreo", todos_disponibles)]
  end

  # -----------------------------------------------------------------------------------------------
  # 1. Flujo completo
  # -----------------------------------------------------------------------------------------------

  defp probar_flujo_completo do
    puerto = 4001

    {estado_usuario, cuerpo_usuario} = crear_usuario(puerto)
    usuario_id = cuerpo_usuario["usuario_id"]
    usuario_creado = verificar("crear usuario responde 201", estado_usuario == 201)

    {estado_vuelo, cuerpo_vuelo} = crear_vuelo(puerto, 2, 2, 2)
    vuelo_id = cuerpo_vuelo["vuelo_id"]
    vuelo_creado = verificar("crear vuelo responde 201", estado_vuelo == 201)

    {estado_consulta, _cuerpo_consulta} = pedir(:get, puerto, "/vuelos/#{vuelo_id}", nil)
    vuelo_consultado = verificar("consultar el vuelo responde 200", estado_consulta == 200)

    {estado_reserva, _cuerpo_reserva} = reservar(puerto, vuelo_id, usuario_id)
    reserva_hecha = verificar("reservar responde 201", estado_reserva == 201)

    {estado_reserva_repetida, _cuerpo} = reservar(puerto, vuelo_id, usuario_id)

    reserva_repetida_rechazada =
      verificar("reservar de nuevo responde 409", estado_reserva_repetida == 409)

    {estado_compra, _cuerpo_compra} = comprar(puerto, vuelo_id, usuario_id)
    compra_hecha = verificar("comprar 1 asiento responde 201", estado_compra == 201)

    {estado_compra_repetida, _cuerpo} = comprar(puerto, vuelo_id, usuario_id)

    compra_repetida_rechazada =
      verificar("comprar de nuevo responde 409", estado_compra_repetida == 409)

    asientos_libres = consultar_asientos_libres(puerto, vuelo_id)

    asientos_descontados =
      verificar(
        "al vuelo le quedan 5 de 6 asientos (tiene #{inspect(asientos_libres)})",
        asientos_libres == 5
      )

    resultados = [
      usuario_creado,
      vuelo_creado,
      vuelo_consultado,
      reserva_hecha,
      reserva_repetida_rechazada,
      compra_hecha,
      compra_repetida_rechazada,
      asientos_descontados
    ]

    {resultados, %{usuario_id: usuario_id, vuelo_id: vuelo_id}}
  end

  # -----------------------------------------------------------------------------------------------
  # 2. Sobreventa
  # -----------------------------------------------------------------------------------------------

  defp probar_sobreventa do
    {estado_vuelo, cuerpo_vuelo} = crear_vuelo(4001, 4, 3, 3)
    vuelo_id = cuerpo_vuelo["vuelo_id"]
    vuelo_creado = verificar("crear el vuelo de 10 asientos responde 201", estado_vuelo == 201)

    indices_compradores = Enum.to_list(1..@cantidad_compradores)

    # Los pedidos se reparten entre los tres nodos según el número de comprador.
    respuestas_usuarios =
      en_paralelo(indices_compradores, 20, fn indice ->
        crear_usuario(puerto_para_indice(indice))
      end)

    usuarios_ids =
      Enum.map(respuestas_usuarios, fn {_estado, cuerpo} -> cuerpo["usuario_id"] end)

    usuarios_creados =
      verificar(
        "se crearon los #{@cantidad_compradores} usuarios",
        contar_estado(respuestas_usuarios, 201) == @cantidad_compradores
      )

    usuarios_con_indice = Enum.zip(indices_compradores, usuarios_ids)

    respuestas_reservas =
      en_paralelo(usuarios_con_indice, @cantidad_compradores, fn {indice, usuario_id} ->
        reservar(puerto_para_indice(indice), vuelo_id, usuario_id)
      end)

    reservas_hechas =
      verificar(
        "los #{@cantidad_compradores} reservaron (una reserva no ocupa asiento)",
        contar_estado(respuestas_reservas, 201) == @cantidad_compradores
      )

    respuestas_compras =
      en_paralelo(usuarios_con_indice, @cantidad_compradores, fn {indice, usuario_id} ->
        comprar(puerto_para_indice(indice), vuelo_id, usuario_id)
      end)

    compras_exitosas = contar_estado(respuestas_compras, 201)
    IO.puts("   respuestas a las compras: #{inspect(contar_por_estado(respuestas_compras))}")

    exactamente_diez =
      verificar(
        "se vendieron exactamente 10 asientos (compras con 201: #{compras_exitosas})",
        compras_exitosas == 10
      )

    [vuelo_creado, usuarios_creados, reservas_hechas, exactamente_diez]
  end

  # -----------------------------------------------------------------------------------------------
  # 3. Caídas
  # -----------------------------------------------------------------------------------------------

  defp probar_caidas(datos_flujo) do
    resultados_por_nodo =
      Enum.map(@nodos, fn nodo -> probar_caida_de_un_nodo(nodo, datos_flujo) end)

    Enum.concat(resultados_por_nodo)
  end

  defp probar_caida_de_un_nodo(nodo, datos_flujo) do
    vuelo_id = datos_flujo.vuelo_id
    usuario_id = datos_flujo.usuario_id
    puerto_vivo = puerto_de_otro_nodo(nodo)

    IO.puts("-- se mata #{nodo}; se consulta por el puerto #{puerto_vivo}")
    ejecutar_docker_compose(["kill", nodo])

    vuelo_responde =
      esperar_hasta(fn -> consultar_asientos_libres(puerto_vivo, vuelo_id) == 5 end)

    vuelo_restaurado =
      verificar("sin #{nodo}, el vuelo responde con sus 5 asientos libres", vuelo_responde)

    compra_conservada =
      esperar_hasta(fn ->
        {estado, _cuerpo} = comprar(puerto_vivo, vuelo_id, usuario_id)
        estado == 409
      end)

    compra_sobrevivio =
      verificar(
        "sin #{nodo}, la compra sigue registrada (comprar de nuevo da 409)",
        compra_conservada
      )

    IO.puts("-- se levanta #{nodo}")
    ejecutar_docker_compose(["start", nodo])

    nodo_volvio =
      esperar_hasta(fn -> cantidad_nodos_disponibles(puerto_vivo) == 3 end)

    cluster_completo = verificar("#{nodo} volvió al cluster", nodo_volvio)

    IO.puts(
      "   esperando #{div(@espera_despues_de_levantar_ms, 1000)} s a que se recreen las copias"
    )

    Process.sleep(@espera_despues_de_levantar_ms)

    [vuelo_restaurado, compra_sobrevivio, cluster_completo]
  end

  # -----------------------------------------------------------------------------------------------
  # Pedidos a la API
  # -----------------------------------------------------------------------------------------------

  defp crear_usuario(puerto) do
    pedir(:post, puerto, "/usuarios", %{"mail_usuario" => @mail_de_prueba})
  end

  defp crear_vuelo(puerto, asientos_ventana, asientos_pasillo, asientos_centro) do
    datos_vuelo = %{
      "vuelo_nombre" => "PRUEBA",
      "vuelo_avion" => "A320",
      "vuelo_origen" => "EZE",
      "vuelo_destino" => "BRC",
      "vuelo_fecha_salida" => "2027-03-10",
      "vuelo_fecha_llegada" => "2027-03-10",
      "vuelo_hora_salida" => "10:00:00",
      "vuelo_hora_llegada" => "12:00:00",
      "vuelo_asiento_ventana" => asientos_ventana,
      "vuelo_asiento_pasillo" => asientos_pasillo,
      "vuelo_asiento_centro" => asientos_centro,
      "vuelo_tiempo_oferta_minutos" => @tiempo_oferta_minutos
    }

    pedir(:post, puerto, "/vuelos", datos_vuelo)
  end

  defp reservar(puerto, vuelo_id, usuario_id) do
    pedir(:post, puerto, "/vuelos/#{vuelo_id}/reservas", %{"usuario_id" => usuario_id})
  end

  defp comprar(puerto, vuelo_id, usuario_id) do
    ruta = "/vuelos/#{vuelo_id}/reservas/#{usuario_id}/compra"
    pedir(:post, puerto, ruta, %{"cualquiera" => 1})
  end

  # Devuelve la suma de asientos libres del vuelo, o nil si no respondió 200.
  defp consultar_asientos_libres(puerto, vuelo_id) do
    {estado, cuerpo} = pedir(:get, puerto, "/vuelos/#{vuelo_id}", nil)

    if estado == 200 do
      cuerpo["vuelo_asiento_ventana"] + cuerpo["vuelo_asiento_pasillo"] +
        cuerpo["vuelo_asiento_centro"]
    else
      nil
    end
  end

  defp cantidad_nodos_disponibles(puerto) do
    {estado, cuerpo} = pedir(:get, puerto, "/monitoreo", nil)

    if estado == 200 do
      Enum.count(cuerpo["nodos"], fn nodo -> nodo["estado"] != "no_disponible" end)
    else
      0
    end
  end

  # Hace el pedido HTTP directo a un nodo (sin pasar por nginx) y devuelve {estado, cuerpo}.
  # Si no hay conexión, devuelve {0, mensaje}. Sin reintentos automáticos: cada pedido cuenta.
  defp pedir(metodo, puerto, ruta, cuerpo) do
    opciones = [
      method: metodo,
      url: "http://localhost:#{puerto}/api#{ruta}",
      retry: false,
      receive_timeout: 15_000
    ]

    opciones_con_cuerpo =
      if cuerpo == nil do
        opciones
      else
        Keyword.put(opciones, :json, cuerpo)
      end

    case Req.request(opciones_con_cuerpo) do
      {:ok, respuesta} -> {respuesta.status, respuesta.body}
      {:error, excepcion} -> {0, Exception.message(excepcion)}
    end
  end

  # -----------------------------------------------------------------------------------------------
  # Auxiliares
  # -----------------------------------------------------------------------------------------------

  defp verificar(descripcion, condicion) do
    if condicion do
      IO.puts("   ✔ #{descripcion}")
    else
      IO.puts("   ✘ #{descripcion}")
    end

    condicion
  end

  # Corre la función para cada elemento, con hasta `maximo_simultaneos` a la vez, y devuelve los
  # resultados en el mismo orden.
  defp en_paralelo(elementos, maximo_simultaneos, funcion) do
    resultados =
      Task.async_stream(elementos, funcion,
        max_concurrency: maximo_simultaneos,
        timeout: 60_000
      )

    Enum.map(resultados, fn {:ok, resultado} -> resultado end)
  end

  defp contar_estado(respuestas, estado_buscado) do
    Enum.count(respuestas, fn {estado, _cuerpo} -> estado == estado_buscado end)
  end

  defp contar_por_estado(respuestas) do
    Enum.frequencies_by(respuestas, fn {estado, _cuerpo} -> estado end)
  end

  defp puerto_para_indice(indice) do
    Enum.at([4001, 4002, 4003], rem(indice, 3))
  end

  defp puerto_de_otro_nodo(nodo_caido) do
    otros_nodos = List.delete(@nodos, nodo_caido)
    Map.fetch!(@puertos_por_nodo, List.first(otros_nodos))
  end

  # Repite la condición cada segundo hasta que dé true o pase la espera máxima.
  defp esperar_hasta(condicion) do
    momento_limite = System.monotonic_time(:millisecond) + @espera_maxima_ms
    esperar_hasta(condicion, momento_limite)
  end

  defp esperar_hasta(condicion, momento_limite) do
    cond do
      condicion.() ->
        true

      System.monotonic_time(:millisecond) >= momento_limite ->
        false

      true ->
        Process.sleep(@intervalo_entre_intentos_ms)
        esperar_hasta(condicion, momento_limite)
    end
  end

  defp ejecutar_docker_compose(argumentos) do
    raiz_del_repo = Path.expand("..", __DIR__)

    {salida, codigo_salida} =
      System.cmd("docker", ["compose" | argumentos], cd: raiz_del_repo, stderr_to_stdout: true)

    if codigo_salida != 0 do
      IO.puts("   (docker compose #{Enum.join(argumentos, " ")} falló: #{salida})")
    end
  end
end

PruebasCluster.correr()
