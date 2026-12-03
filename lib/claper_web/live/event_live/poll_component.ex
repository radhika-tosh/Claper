defmodule ClaperWeb.EventLive.PollComponent do
  use ClaperWeb, :live_component

  @impl true
  def render(assigns) do
    assigns = assign_new(assigns, :focus_mode, fn -> false end)

    ~H"""
    <div class="wd-card px-4 pb-4 pt-4">
      <div class="mb-4 text-center">
        <p class="wd-label text-[0.68rem]">{gettext("And the award for")}</p>
        <p class="wd-display mt-1 text-[1.75rem]">{@poll.title}</p>
        <p :if={@poll.multiple} class="wd-muted mt-1 text-xs">
          {gettext("Select one or multiple options")}
        </p>
      </div>

      <div id="poll-options" class="flex flex-col gap-2.5 empty:hidden">
        <%= for {opt, idx} <- visible_opts(@poll, @current_poll_vote, @show_results) do %>
          <%= if @current_poll_vote != [] do %>
            <% voted = Enum.any?(@current_poll_vote, &(&1.poll_opt_id == opt.id)) %>
            <div class={["wd-option", voted && "is-voted"]}>
              <div
                class="wd-option-fill"
                style={"width: #{if @show_results, do: opt.percentage, else: 0}%;"}
              >
              </div>
              <span class="relative z-10 flex min-w-0 items-center gap-3">
                <span class="wd-radio"><span :if={voted}></span></span>
                <span class="min-w-0 flex-1">{opt.content}</span>
              </span>
              <span :if={@show_results} class="relative z-10 shrink-0 text-xs">
                {opt.percentage}% ({opt.vote_count})
              </span>
            </div>
          <% else %>
            <% selected = Enum.member?(@selected_poll_opt, "#{idx}") %>
            <button
              id={"poll-opt-#{idx}"}
              phx-click="select-poll-opt"
              phx-value-opt={idx}
              aria-pressed={to_string(selected)}
              class="wd-option"
            >
              <div
                class="wd-option-fill"
                style={"width: #{if @show_results, do: opt.percentage, else: 0}%;"}
              >
              </div>
              <span class="relative z-10 flex min-w-0 items-center gap-3">
                <span class="wd-radio"><span :if={selected}></span></span>
                <span class="min-w-0 flex-1">{opt.content}</span>
              </span>
              <span :if={@show_results} class="relative z-10 shrink-0 text-xs">
                {opt.percentage}% ({opt.vote_count})
              </span>
            </button>
          <% end %>
        <% end %>
      </div>

      <form
        :if={Claper.Polls.has_extra_opts?(@poll) && @current_poll_vote == []}
        id="poll-extra-form"
        phx-change="select-poll-opt"
        class="mt-4"
      >
        <% extra_selected = extra_selected?(@poll, @selected_poll_opt) %>
        <% dropdown_only? = @poll |> Claper.Polls.split_opts() |> elem(0) == [] %>
        <label for="poll-extra-select" class="wd-label mb-1.5 block text-center text-[0.68rem]">
          {if dropdown_only?,
            do: gettext("Pick your winner"),
            else: gettext("Or vote for someone else")}
        </label>
        <select
          id="poll-extra-select"
          name="opt"
          class={["wd-select", extra_selected && "is-selected"]}
        >
          <option value="" selected={!extra_selected}>
            {if dropdown_only?, do: gettext("Choose someone…"), else: gettext("Someone else…")}
          </option>
          <%= for {opt, idx} <- extra_opts(@poll) do %>
            <option value={idx} selected={Enum.member?(@selected_poll_opt, "#{idx}")}>
              {opt.content}
            </option>
          <% end %>
        </select>
      </form>

      <%= cond do %>
        <% @current_poll_vote != [] -> %>
          <button type="button" disabled data-submitted class="wd-button is-done mt-5">
            {gettext("Vote recorded")} ✓
          </button>
        <% @selected_poll_opt == [] -> %>
          <button type="button" disabled class="wd-button mt-5">
            {gettext("Vote")}
          </button>
        <% true -> %>
          <button phx-click="vote" phx-disable-with="…" class="wd-button mt-5">
            {gettext("Vote")}
          </button>
      <% end %>
    </div>
    """
  end

  # Buttons shown in the list: nominees + promoted choices. After voting, also
  # the dropdown choice this guest picked and, if results are visible, the
  # other dropdown choices that have votes.
  defp visible_opts(poll, current_vote, show_results) do
    {buttons, dropdown} = Claper.Polls.split_opts(poll)
    voted_ids = MapSet.new(current_vote, & &1.poll_opt_id)

    shown =
      Enum.filter(dropdown, fn {opt, _} ->
        MapSet.member?(voted_ids, opt.id) or
          (show_results and current_vote != [] and (opt.vote_count || 0) > 0)
      end)

    buttons ++ shown
  end

  defp extra_opts(poll), do: poll |> Claper.Polls.split_opts() |> elem(1)

  defp extra_selected?(poll, selected) do
    extra_idx = MapSet.new(extra_opts(poll), fn {_, idx} -> "#{idx}" end)
    Enum.any?(selected, &MapSet.member?(extra_idx, &1))
  end

  def toggle_poll(js \\ %JS{}) do
    js
    |> JS.toggle(
      out: "animate__animated animate__zoomOut",
      in: "animate__animated animate__zoomIn",
      to: "#collapsed-poll",
      time: 50
    )
    |> JS.toggle(
      out: "animate__animated animate__zoomOut",
      in: "animate__animated animate__zoomIn",
      to: "#extended-poll"
    )
  end
end
