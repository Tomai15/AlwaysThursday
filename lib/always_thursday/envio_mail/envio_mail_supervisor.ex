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

  # Recibe un mail ya armado (%Swoosh.Email{}). Devuelve {:ok, pid_envio} cuando el Task ya está
  # corriendo, sin esperar al SMTP.
  def start_envio(%Swoosh.Email{} = mail) do
    especificacion = %{
      id: EnvioMail,
      start: {EnvioMail, :start_link, [mail]},
      restart: :transient
    }

    DynamicSupervisor.start_child(__MODULE__, especificacion)
  end
end
