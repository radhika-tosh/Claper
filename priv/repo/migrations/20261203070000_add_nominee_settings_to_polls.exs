defmodule Claper.Repo.Migrations.AddNomineeSettingsToPolls do
  use Ecto.Migration

  # Wedding-awards mode: the first `nominee_count` choices of a single-answer
  # poll are buttons, the rest sit in a "Someone else" dropdown, and a dropdown
  # choice becomes a button once it has `promote_threshold` votes.
  def change do
    alter table(:polls) do
      add :nominee_count, :integer, null: false, default: 4
      add :promote_threshold, :integer, null: false, default: 3
    end
  end
end
