defmodule Firefly.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """

  alias Firefly.Accounts.User
  alias Firefly.Groups

  @app :firefly

  @doc """
  Runs the control migrations on the host database's `control` schema
  first (see `Firefly.Control.Migrator`), then the forum migrations.
  """
  def migrate do
    load_app()

    {:ok, _, _} =
      Ecto.Migrator.with_repo(Firefly.Control.Repo, fn _repo ->
        Firefly.Control.migrate()
      end)

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  @doc """
  Re-encrypts every secret not yet under the current vault key
  (`bin/firefly eval Firefly.Release.rotate_vault`; see `Firefly.Vault`).
  """
  def rotate_vault do
    load_app()

    {:ok, counts, _} =
      Ecto.Migrator.with_repo(Firefly.Repo, fn _repo ->
        {:ok, _vault} = Firefly.Vault.start_link()
        Firefly.Vault.rotate()
      end)

    counts
  end

  @doc """
  Creates an admin and prints their generated password, for a new
  forum's first login:

      bin/firefly eval 'Firefly.Release.create_admin("ada", "ada@example.com")'
  """
  def create_admin(username, email) do
    load_app()
    password = Base.url_encode64(:crypto.strong_rand_bytes(18))

    {:ok, result, _} =
      Ecto.Migrator.with_repo(Firefly.Repo, fn repo ->
        repo.transaction(fn ->
          with {:ok, user} <- insert_admin(repo, username, email, password),
               {:ok, _} <- Groups.add_role(user, Groups.staff_group("admin")) do
            user
          else
            {:error, changeset} -> repo.rollback(changeset)
          end
        end)
      end)

    case result do
      {:ok, user} -> IO.puts("Created the admin #{user.username}.\nPassword: #{password}")
      {:error, changeset} -> raise ArgumentError, errors(changeset)
    end
  end

  # Trusted like `Accounts.create_user/1`'s accounts, but with a password.
  defp insert_admin(repo, username, email, password) do
    %User{confirmed_at: DateTime.utc_now(:second), trust_level: 1}
    |> User.registration_changeset(%{
      "username" => username,
      "email" => email,
      "password" => password
    })
    |> repo.insert()
  end

  defp errors(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, opts} ->
      Regex.replace(~r/%{(\w+)}/, message, fn _, key ->
        to_string(opts[String.to_existing_atom(key)])
      end)
    end)
    |> Enum.map_join("; ", fn {field, messages} -> "#{field} #{Enum.join(messages, ", ")}" end)
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    # Many platforms require SSL when connecting to the database
    Application.ensure_all_started(:ssl)
    Application.ensure_loaded(@app)
  end
end
