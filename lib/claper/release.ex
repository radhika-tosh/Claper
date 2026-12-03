defmodule Claper.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """
  @app :claper

  def migrate do
    load_app()

    Application.ensure_all_started(:ssl)

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  def seeds do
    load_app()

    for repo <- repos() do
      {:ok, _, _} =
        Ecto.Migrator.with_repo(repo, fn _repo ->
          seed_script = Application.app_dir(@app, "priv/repo/seeds.exs")
          Code.eval_file(seed_script)
        end)
    end
  end

  @doc """
  Imports the wedding award polls (priv/wedding) into the event whose code is
  in WEDDING_AWARDS_EVENT. No-op when the variable is unset.
  """
  def wedding_awards do
    case System.get_env("WEDDING_AWARDS_EVENT") do
      code when is_binary(code) and code != "" ->
        load_app()
        Application.ensure_all_started(:ssl)

        for repo <- repos() do
          {:ok, _, _} =
            Ecto.Migrator.with_repo(repo, fn _ ->
              if System.get_env("WEDDING_RESET_VOTES") == "yes",
                do: Claper.WeddingAwards.reset_votes(code)

              Claper.WeddingAwards.sync(code)
            end)
        end

      _ ->
        :ok
    end
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
  end
end
