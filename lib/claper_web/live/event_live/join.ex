defmodule ClaperWeb.EventLive.Join do
  use ClaperWeb, :live_view

  on_mount(ClaperWeb.AttendeeLiveAuth)

  @impl true
  def mount(params, session, socket) do
    with %{"locale" => locale} <- session do
      Gettext.put_locale(ClaperWeb.Gettext, locale)
    end

    # UUID only: integer ids are sequential and would allow enumerating events.
    last_event = Claper.Events.get_event_with_uuid(params["disconnected_from"])

    {:ok, socket |> assign(:last_event, last_event)}
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  @impl true
  def handle_event("join", %{"event" => %{"code" => code}}, socket) do
    {:noreply, socket |> push_navigate(to: ~p"/e/#{String.downcase(code)}")}
  end

  defp apply_action(socket, :join, _params) do
    socket
    |> redirect(to: "/")
  end

  defp apply_action(socket, :index, _params) do
    # Only redirect to an event that exists and is active; the event page
    # sends unknown codes back to "/", which would otherwise loop.
    with code when is_binary(code) <- Application.get_env(:claper, :default_event_code),
         %Claper.Events.Event{} <- Claper.Events.get_event_with_code(code) do
      redirect(socket, to: ~p"/e/#{code}")
    else
      _ ->
        socket
        |> assign(:page_title, gettext("Join"))
        |> assign(:event, nil)
    end
  end
end
