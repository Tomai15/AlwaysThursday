defmodule AlwaysThursday.EnvioMail.EnvioMailSupervisor do
  @moduledoc """
  Arranca un `Task` por mail. El hijo tiene `restart: :transient`: si termina con
  error se vuelve a levantar con el mismo mail; si termina con `:normal`, no.

  El presupuesto es de todo el supervisor: 100 reinicios en 10 segundos. Un solo
  mail, que espera 60 segundos entre intentos, no lo agota. Una ráfaga de fallos
  sí puede tirar abajo este supervisor y perder los envíos en curso.
  """
  use DynamicSupervisor

  alias AlwaysThursday.EnvioMail.EnvioMail

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    DynamicSupervisor.init(strategy: :one_for_one, max_restarts: 100, max_seconds: 10)
  end

  # Las ofertas incluyen los datos que necesita la tarea para verificar la vigencia.
  def start_envio({:oferta, _usuario_id, _vuelo_id, _fin_oferta, %Swoosh.Email{}} = envio) do
    iniciar_tarea(envio)
  end

  def start_envio(%Swoosh.Email{} = mail) do
    iniciar_tarea(mail)
  end

  defp iniciar_tarea(envio) do
    especificacion = %{
      id: EnvioMail,
      start: {EnvioMail, :start_link, [envio]},
      restart: :transient
    }

    DynamicSupervisor.start_child(__MODULE__, especificacion)
  end
end
