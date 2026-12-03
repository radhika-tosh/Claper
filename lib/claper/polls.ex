defmodule Claper.Polls do
  @moduledoc """
  The Polls context.
  """

  import Ecto.Query, warn: false
  alias Claper.Repo

  alias Claper.Polls.Poll
  alias Claper.Polls.PollOpt
  alias Claper.Polls.PollVote

  @doc """
  Returns the list of polls for a given presentation file.

  ## Examples

      iex> list_polls(123)
      [%Poll{}, ...]

  """
  def list_polls(presentation_file_id) do
    from(p in Poll,
      where: p.presentation_file_id == ^presentation_file_id,
      order_by: [asc: p.id, asc: p.position]
    )
    |> Repo.all()
    |> Repo.preload([:poll_opts])
  end

  @doc """
  Returns the list of polls for a given presentation file and a given position.

  ## Examples

      iex> list_polls_at_position(123, 0)
      [%Poll{}, ...]

  """
  def list_polls_at_position(presentation_file_id, position) do
    from(p in Poll,
      where: p.presentation_file_id == ^presentation_file_id and p.position == ^position,
      order_by: [asc: p.id]
    )
    |> Repo.all()
    |> Repo.preload([:poll_opts])
  end

  @doc """
  Gets a single poll and set percentages for each poll options.

  Raises `Ecto.NoResultsError` if the Poll does not exist.

  ## Examples

      iex> get_poll!(123)
      %Poll{}

      iex> get_poll!(456)
      ** (Ecto.NoResultsError)

  """
  def get_poll!(id),
    do:
      Repo.get!(Poll, id)
      |> Repo.preload(
        poll_opts:
          from(
            o in PollOpt,
            order_by: [asc: o.id]
          )
      )
      |> set_percentages()

  @doc """
  Gets a single poll scoped to the given event.

  Returns `nil` if the poll does not exist or does not belong to the event.
  """
  def get_poll_for_event(id, event_id) do
    from(p in Poll,
      join: pf in assoc(p, :presentation_file),
      where: p.id == ^id and pf.event_id == ^event_id
    )
    |> Repo.one()
    |> case do
      nil ->
        nil

      poll ->
        poll
        |> Repo.preload(
          poll_opts:
            from(
              o in PollOpt,
              order_by: [asc: o.id]
            )
        )
        |> set_percentages()
    end
  end

  @doc """
  Gets a single poll for a given position.

  ## Examples

      iex> get_poll!(123, 0)
      %Poll{}

  """
  def get_poll_current_position(presentation_file_id, position) do
    from(p in Poll,
      where:
        p.position == ^position and p.presentation_file_id == ^presentation_file_id and
          p.enabled == true
    )
    |> Repo.one()
    |> Repo.preload(
      poll_opts:
        from(
          o in PollOpt,
          order_by: [asc: o.id]
        )
    )
    |> set_percentages()
  end

  @doc """
  Calculate percentage of all poll options for a given poll.

  ## Examples

      iex> set_percentages(poll)
      %Poll{}

  """
  def set_percentages(%Poll{poll_opts: poll_opts} = poll) when is_list(poll_opts) do
    total = Enum.map(poll.poll_opts, fn e -> e.vote_count end) |> Enum.sum()

    %{
      poll
      | poll_opts:
          poll.poll_opts
          |> Enum.map(fn o -> %{o | percentage: calculate_percentage(o, total)} end)
    }
  end

  def set_percentages(poll), do: poll

  defp calculate_percentage(opt, total) do
    if total > 0,
      do: Float.round(opt.vote_count / total * 100) |> :erlang.float_to_binary(decimals: 0),
      else: 0
  end

  @doc """
  Creates a poll.

  ## Examples

      iex> create_poll(%{field: value})
      {:ok, %Poll{}}

      iex> create_poll(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_poll(attrs \\ %{}) do
    %Poll{}
    |> Poll.create_changeset(attrs)
    |> Repo.insert()
    |> case do
      {:ok, poll} ->
        poll = Repo.preload(poll, presentation_file: :event)
        broadcast({:ok, poll, poll.presentation_file.event.uuid}, :poll_created)

      {:error, changeset} ->
        {:error, %{changeset | action: :insert}}
    end
  end

  @doc """
  Updates a poll.

  ## Examples

      iex> update_poll("123e4567-e89b-12d3-a456-426614174000", poll, %{field: new_value})
      {:ok, %Poll{}}

      iex> update_poll("123e4567-e89b-12d3-a456-426614174000", poll, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_poll(event_uuid, %Poll{} = poll, attrs) do
    poll
    |> Poll.changeset(attrs)
    |> Repo.update()
    |> case do
      {:ok, poll} ->
        broadcast({:ok, poll, event_uuid}, :poll_updated)

      {:error, changeset} ->
        {:error, %{changeset | action: :update}}
    end
  end

  @doc """
  Deletes a poll.

  ## Examples

      iex> delete_poll("123e4567-e89b-12d3-a456-426614174000", poll)
      {:ok, %Poll{}}

      iex> delete_poll("123e4567-e89b-12d3-a456-426614174000", poll)
      {:error, %Ecto.Changeset{}}

  """
  def delete_poll(event_uuid, %Poll{} = poll) do
    {:ok, poll} = Repo.delete(poll)
    broadcast({:ok, poll, event_uuid}, :poll_deleted)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking poll changes.

  ## Examples

      iex> change_poll(poll)
      %Ecto.Changeset{data: %Poll{}}

  """
  def change_poll(%Poll{} = poll, attrs \\ %{}) do
    Poll.changeset(poll, attrs)
  end

  @doc """
  Add an empty poll opt to a poll changeset.
  """
  def add_poll_opt(changeset) do
    changeset
    |> Ecto.Changeset.put_assoc(
      :poll_opts,
      Ecto.Changeset.get_field(changeset, :poll_opts) ++ [%PollOpt{}]
    )
  end

  @doc """
  Append several poll opts at once, one per non-blank line of `text`.
  Lines that duplicate an existing choice (case-insensitive) are skipped.
  """
  def add_poll_opts_from_text(changeset, text) when is_binary(text) do
    existing = Ecto.Changeset.get_field(changeset, :poll_opts)
    # Drop empty placeholder choices so pasting into a fresh poll doesn't leave blanks.
    kept = Enum.reject(existing, &(is_nil(&1.content) or String.trim(&1.content) == ""))
    seen = MapSet.new(kept, &String.downcase(String.trim(&1.content)))

    {new_opts, _} =
      text
      |> String.split(~r/\R/)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.reduce({[], seen}, fn line, {acc, seen} ->
        key = String.downcase(line)

        if MapSet.member?(seen, key),
          do: {acc, seen},
          else: {[%PollOpt{content: line} | acc], MapSet.put(seen, key)}
      end)

    Ecto.Changeset.put_assoc(changeset, :poll_opts, kept ++ Enum.reverse(new_opts))
  end

  # Wedding-awards mode. In a single-answer poll with more than
  # `poll.nominee_count` choices, the first ones are "nominees" shown as
  # buttons and the rest are offered in a "Someone else" dropdown. A dropdown
  # choice is promoted to a button once it has `poll.promote_threshold` votes.

  @doc "True when the poll should render its extra choices as a dropdown."
  def has_extra_opts?(%Poll{multiple: true}), do: false

  def has_extra_opts?(%Poll{poll_opts: opts} = poll) when is_list(opts),
    do: length(opts) > nominee_count(poll)

  def has_extra_opts?(_), do: false

  defp nominee_count(%Poll{nominee_count: n}) when is_integer(n) and n >= 0, do: n
  defp nominee_count(_), do: 4

  defp promote_threshold(%Poll{promote_threshold: n}) when is_integer(n) and n > 0, do: n
  defp promote_threshold(_), do: 3

  @doc """
  Splits a poll's choices into `{buttons, dropdown}`, each a list of
  `{poll_opt, index}` where `index` is the position in `poll.poll_opts`
  (what attendees submit when voting). Buttons are the nominees in their
  original order, then promoted choices with the most votes first.
  """
  def split_opts(%Poll{poll_opts: opts} = poll) do
    indexed = Enum.with_index(opts)

    if has_extra_opts?(poll) do
      {nominees, extras} = Enum.split(indexed, nominee_count(poll))
      threshold = promote_threshold(poll)

      {promoted, rest} =
        Enum.split_with(extras, fn {opt, _} -> (opt.vote_count || 0) >= threshold end)

      {nominees ++ Enum.sort_by(promoted, fn {opt, _} -> -(opt.vote_count || 0) end), rest}
    else
      {indexed, []}
    end
  end

  @doc """
  Choices to show on the presenter screen: the button choices, then up to
  three other dropdown choices that have votes (most votes first).
  """
  def display_opts(%Poll{} = poll) do
    {buttons, dropdown} = split_opts(poll)

    others =
      dropdown
      |> Enum.map(&elem(&1, 0))
      |> Enum.filter(&((&1.vote_count || 0) > 0))
      |> Enum.sort_by(&(-&1.vote_count))
      |> Enum.take(3)

    Enum.map(buttons, &elem(&1, 0)) ++ others
  end

  @doc """
  Remove a poll opt from a poll changeset.
  """
  def remove_poll_opt(changeset, poll_opt) do
    changeset
    |> Ecto.Changeset.put_assoc(
      :poll_opts,
      Ecto.Changeset.get_field(changeset, :poll_opts) -- [poll_opt]
    )
  end

  @doc """
  Records one immutable ballot per poll and participant.

  Multiple-choice options must be submitted together. Replays return
  `{:error, :already_voted}` without changing counts or broadcasting.
  """
  def vote(voter, event_uuid, poll_opts, poll_id) when is_list(poll_opts) do
    with {:ok, identity} <- voter_identity(voter),
         {:ok, option_ids} <- vote_option_ids(poll_opts) do
      Repo.transaction(fn -> record_ballot(identity, option_ids, poll_id, event_uuid) end)
      |> case do
        {:ok, _} -> broadcast({:ok, get_poll!(poll_id), event_uuid}, :poll_updated)
        {:error, reason} -> {:error, reason}
      end
    end
  end

  def vote(_voter, _event_uuid, _poll_opts, _poll_id), do: {:error, :invalid_options}

  defp record_ballot(identity, option_ids, poll_id, event_uuid) do
    poll = lock_event_poll(poll_id, event_uuid)
    if is_nil(poll) or not poll.enabled, do: Repo.rollback(:not_open)

    options =
      Repo.all(from o in PollOpt, where: o.poll_id == ^poll_id and o.id in ^option_ids)

    if length(options) != length(option_ids) or
         (not poll.multiple and length(option_ids) != 1),
       do: Repo.rollback(:invalid_options)

    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
    ballot = Map.merge(identity, %{poll_id: poll_id, inserted_at: now, updated_at: now})

    ballot_id =
      case Repo.insert_all("poll_ballots", [ballot], on_conflict: :nothing, returning: [:id]) do
        {1, [%{id: id}]} -> id
        {0, []} -> Repo.rollback(:already_voted)
      end

    votes =
      Enum.map(option_ids, fn option_id ->
        Map.merge(identity, %{
          poll_ballot_id: ballot_id,
          poll_id: poll_id,
          poll_opt_id: option_id,
          inserted_at: now,
          updated_at: now
        })
      end)

    Repo.insert_all(PollVote, votes)
    Repo.update_all(from(o in PollOpt, where: o.id in ^option_ids), inc: [vote_count: 1])
  end

  # A poll id from another event must look exactly like a closed poll.
  defp lock_event_poll(poll_id, event_uuid) do
    event_presentation_files =
      from pf in Claper.Presentations.PresentationFile,
        join: e in assoc(pf, :event),
        where: e.uuid == ^event_uuid,
        select: pf.id

    Repo.one(
      from p in Poll,
        where:
          p.id == ^poll_id and
            p.presentation_file_id in subquery(event_presentation_files),
        lock: "FOR SHARE"
    )
  end

  defp voter_identity(user_id) when is_integer(user_id) and user_id > 0,
    do: {:ok, %{user_id: user_id, attendee_identifier: nil}}

  defp voter_identity(identifier) when is_binary(identifier) and byte_size(identifier) > 0,
    do: {:ok, %{user_id: nil, attendee_identifier: identifier}}

  defp voter_identity(_), do: {:error, :invalid_identity}

  defp vote_option_ids(options) do
    if options != [] and
         Enum.all?(options, fn
           %{id: id} when is_integer(id) and id > 0 -> true
           _ -> false
         end) do
      {:ok, options |> Enum.map(& &1.id) |> Enum.uniq()}
    else
      {:error, :invalid_options}
    end
  end

  def disable_all(presentation_file_id, position) do
    from(p in Poll,
      where: p.presentation_file_id == ^presentation_file_id and p.position == ^position
    )
    |> Repo.update_all(set: [enabled: false])
  end

  def set_enabled(id) do
    get_poll!(id)
    |> Ecto.Changeset.change(enabled: true)
    |> Repo.update()
  end

  def set_disabled(id) do
    get_poll!(id)
    |> Ecto.Changeset.change(enabled: false)
    |> Repo.update()
  end

  defp broadcast({:ok, poll, event_uuid}, event) do
    Phoenix.PubSub.broadcast(
      Claper.PubSub,
      "event:#{event_uuid}",
      {event, poll}
    )

    {:ok, poll}
  end

  @doc """
  Gets a all poll_vote.


  ## Examples

      iex> get_poll_vote!(321, 123)
      [%PollVote{}]

  """
  def get_poll_vote(user_id, poll_id) when is_number(user_id) do
    from(p in PollVote,
      where: p.poll_id == ^poll_id and p.user_id == ^user_id,
      order_by: [asc: p.id]
    )
    |> Repo.all()
  end

  def get_poll_vote(attendee_identifier, poll_id) do
    from(p in PollVote,
      where: p.poll_id == ^poll_id and p.attendee_identifier == ^attendee_identifier,
      order_by: [asc: p.id]
    )
    |> Repo.all()
  end
end
