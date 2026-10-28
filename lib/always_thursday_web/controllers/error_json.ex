defmodule AlwaysThursdayWeb.ErrorJSON do
  @moduledoc """
  Arma la respuesta JSON cuando un request termina en error (404, 500, etc.).
  Ver `render_errors` en config/config.exs.
  """

  # "404.json" -> %{errors: %{detail: "Not Found"}}
  def render(template, _assigns) do
    %{errors: %{detail: Phoenix.Controller.status_message_from_template(template)}}
  end
end
