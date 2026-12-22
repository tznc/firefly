# Script for populating the database. You can run it as:
#
#     mix run priv/repo/seeds.exs
#
# Inside the script, you can read and write to any of your
# repositories directly:
#
#     Firefly.Repo.insert!(%Firefly.SomeSchema{})
#
# We recommend using the bang functions (`insert!`, `update!`
# and so on) as they will fail if something goes wrong.
alias Firefly.{Accounts, Discussion, Groups, Repo}

# For development only: the password is too weak for the registration form.
create_user = fn username ->
  {:ok, user} =
    Accounts.create_user(%{
      username: username,
      name: username,
      email: "#{username}@example.com"
    })

  user
  |> Ecto.Changeset.change(password_hash: Bcrypt.hash_pwd_salt("password"))
  |> Repo.update()
end

IO.puts("~~~~~ INITIALIZING FIREFLY SEEDS ~~~~~")
IO.puts("-- CREATING ROLES --")

admin_role = Groups.staff_group("admin")

IO.puts("-- CREATING USERS --")

IO.puts("---- Admin von Hornclaw ----")

{:ok, admin} =
  create_user.("admin")

{:ok, _} = Groups.add_role(admin, admin_role)

IO.puts("---- Bob Vladbob ----")

{:ok, bob} =
  create_user.("bob")

IO.puts("---- Alice McStinkerton ----")

{:ok, alice} =
  create_user.("alice")

IO.puts("-- CREATING CATEGORIES --")
IO.puts("---- Elixir ----")

{:ok, elixir} =
  Discussion.create_category(%{title: "Elixir"})

IO.puts("---- Elm ----")

{:ok, elm} =
  Discussion.create_category(%{title: "Elm"})

IO.puts("-- CREATING THREADS --")
IO.puts("---- OTP is cool ----")

{:ok, otp_is_cool} =
  Discussion.create_thread(elixir, bob, %{title: "OTP is cool", body: "Don't you think?"})

{:ok, _elm_mdl} =
  Discussion.create_thread(elm, alice, %{
    title: "elm-mdl",
    body: "What's the story on this library these days?"
  })

IO.puts("-- CREATING POSTS --")
{:ok, _otp_post} = Discussion.create_post(otp_is_cool, alice, %{body: "I really do"})
