defmodule Claper.WeddingAwards do
  @moduledoc """
  Creates/updates the wedding award polls from `priv/wedding/awards.txt` and
  the group member lists in `priv/wedding/members/<group>.txt`.

  Runs at release start when `WEDDING_AWARDS_EVENT` is set (see
  `Claper.Release.wedding_awards/0`), so editing the text files and
  redeploying is all it takes. Locally:

      mix run -e 'Claper.WeddingAwards.sync("raghav")'

  Safety: an award that already has votes is never modified, and awards are
  matched by title so re-running never creates duplicates. Polls this module
  did not create (no matching title) are left alone.
  """

  import Ecto.Query
  require Logger

  alias Claper.Repo
  alias Claper.Events.Event
  alias Claper.Polls.Poll

  @separator " · "

  @doc "Parses awards.txt into `[%{group, title, nominees, other?}]`."
  def parse(text) do
    text
    |> String.split(~r/\R/)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))
    |> Enum.reduce({nil, []}, fn line, {group, acc} ->
      case String.split(line, ~r/\s+-\s*|\s*-\s+|-$/, parts: 2) do
        [title, rest] when group != nil ->
          names =
            rest |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

          {nominees, others} = Enum.split_with(names, &(String.downcase(&1) != "other"))

          award = %{
            group: group,
            title: String.trim(title),
            nominees: nominees,
            other?: others != [] or nominees == []
          }

          {group, [award | acc]}

        _ ->
          {line |> String.replace(~r/\s+awards?$/i, "") |> String.trim(), acc}
      end
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  @doc "Reads one name per line from members/<group>.txt (missing file = no members)."
  def members(dir, group) do
    path = Path.join([dir, "members", String.downcase(group) <> ".txt"])

    if File.exists?(path) do
      path
      |> File.read!()
      |> String.split(~r/\R/)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))
    else
      []
    end
  end

  @doc "Poll title shown to guests, e.g. \"CSU · Google baba\"."
  def poll_title(%{group: group, title: title}), do: group_label(group) <> @separator <> title

  defp group_label(group) do
    if String.length(group) <= 3, do: String.upcase(group), else: String.capitalize(group)
  end

  @doc """
  Choices for an award: the nominees (kept exactly as written, duplicates
  included), then group members not already nominated when "Other" is set,
  sorted A–Z for the dropdown.
  """
  def choices(award, members) do
    nominated = MapSet.new(award.nominees, &String.downcase/1)

    extras =
      if award.other? do
        members
        |> Enum.uniq_by(&String.downcase/1)
        |> Enum.reject(&MapSet.member?(nominated, String.downcase(&1)))
        |> Enum.sort_by(&String.downcase/1)
      else
        []
      end

    award.nominees ++ extras
  end

  @doc """
  Deletes every vote on the event's polls and zeroes the counts. Used to wipe
  a rehearsal before the real event (WEDDING_RESET_VOTES=yes at boot).
  """
  def reset_votes(event_code) do
    code = event_code |> String.trim() |> String.downcase()

    poll_ids =
      from(p in Poll,
        join: pf in assoc(p, :presentation_file),
        join: e in assoc(pf, :event),
        where: e.code == ^code,
        select: p.id
      )
      |> Repo.all()

    {votes, _} = Repo.delete_all(from v in Claper.Polls.PollVote, where: v.poll_id in ^poll_ids)

    Repo.update_all(from(o in Claper.Polls.PollOpt, where: o.poll_id in ^poll_ids),
      set: [vote_count: 0]
    )

    Logger.warning("[wedding] reset: deleted #{votes} votes on #{length(poll_ids)} awards")
    votes
  end

  def sync(event_code, dir \\ Application.app_dir(:claper, "priv/wedding")) do
    code = event_code |> String.trim() |> String.downcase()

    case Repo.one(from e in Event, where: e.code == ^code, preload: [:presentation_file]) do
      %Event{presentation_file: %{id: pf_id}} ->
        dir
        |> Path.join("awards.txt")
        |> File.read!()
        |> parse()
        |> Enum.map(&sync_award(pf_id, &1, members(dir, &1.group)))

      _ ->
        Logger.warning("[wedding] event #{inspect(code)} not found; skipping award import")
        []
    end
  end

  defp sync_award(pf_id, award, members) do
    title = poll_title(award)
    choices = choices(award, members)

    attrs = %{
      "title" => title,
      "presentation_file_id" => pf_id,
      # Position is the slide index; with no slides every award lives on slide 0.
      "position" => 0,
      "enabled" => false,
      "multiple" => false,
      # Guests must not see live percentages; results are revealed on the projector.
      "show_results" => false,
      "nominee_count" => length(award.nominees),
      "poll_opts" => Enum.map(choices, &%{"content" => &1})
    }

    existing =
      Repo.one(
        from p in Poll,
          where: p.presentation_file_id == ^pf_id and p.title == ^title,
          preload: [:poll_opts],
          limit: 1
      )

    result =
      cond do
        choices == [] ->
          {:skipped, "no nominees and no #{award.group} members yet"}

        existing == nil ->
          %Poll{} |> Poll.create_changeset(attrs) |> Repo.insert() |> tag(:created)

        Enum.any?(existing.poll_opts, &((&1.vote_count || 0) > 0)) ->
          {:skipped, "already has votes"}

        Enum.map(existing.poll_opts, & &1.content) == choices and
          existing.nominee_count == length(award.nominees) and existing.position == 0 and
            existing.show_results == false ->
          {:unchanged, nil}

        true ->
          existing
          |> Poll.changeset(Map.drop(attrs, ["enabled", "presentation_file_id"]))
          |> Repo.update()
          |> tag(:updated)
      end

    {status, detail} = result

    Logger.info(
      "[wedding] #{status}: #{title} (#{length(award.nominees)} buttons, #{length(choices) - length(award.nominees)} in dropdown)" <>
        if(detail && status == :skipped, do: " — #{detail}", else: "")
    )

    {status, title}
  end

  defp tag({:ok, _}, status), do: {status, nil}
  defp tag({:error, cs}, _), do: {:skipped, inspect(cs.errors)}
end
