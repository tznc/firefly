defmodule Firefly.Accounts do
  @moduledoc """
  The Accounts context: members' accounts and everything about getting
  into one.

  This module is the context's entry point for users themselves (lookup,
  registration, profile updates, password login, the admin check). Its
  other public modules are:

    * `Firefly.Accounts.User`, `UserIdentity`, `UserIgnore` - the schemas
    * `Firefly.Accounts.Auth` - social logins and single sign-on (OIDC,
      SAML, LDAP, DiscourseConnect) and their Ueberauth strategies, and
      `Auth.DiscourseConnectProvider` (other sites logging in through ours)
    * `Firefly.Accounts.TwoFactor`, `Passkeys`, `WebAuthn` - second factors
    * `Firefly.Accounts.MagicLinks`, `PasswordReset`, `EmailConfirmation`
    * `Firefly.Accounts.AccountDeletion`, `AccountExport`
    * `Firefly.Accounts.ApiKeys` (with the schema `ApiKey`) - API keys
    * `Firefly.Accounts.Ignores`, `Profiles`, `Visits`, `UserSessions`
    * `Firefly.Accounts.Invites` (with the schemas `Invite`,
      `InviteRedemption`) - invitations to join
    * `Firefly.Accounts.UserAdmin`, `UserIPs` - what staff do to accounts
      at `/staff/users`, and the addresses members came from

  Other contexts and the web interface use only these (see `Firefly`).
  """

  use Boundary,
    top_level?: true,
    check: [out: false],
    exports: [
      User,
      ApiKey,
      ApiKeys,
      Auth,
      Auth.DiscourseConnect,
      Auth.SAML,
      Auth.LDAP,
      Auth.DiscourseConnectProvider,
      Auth.DiscourseConnectClient,
      TwoFactor,
      Passkeys,
      WebAuthn,
      MagicLinks,
      PasswordReset,
      Passwords,
      EmailConfirmation,
      AccountDeletion,
      AccountExport,
      Ignores,
      Profiles,
      Visits,
      UserSessions,
      UserSession,
      Invites,
      Invite,
      InviteRedemption,
      UserAdmin,
      UserIPs
    ]

  import Ecto.Query, warn: false

  alias Firefly.Accounts.User
  alias Firefly.Moderation.Screening
  alias Firefly.Plugins.Events
  alias Firefly.{Repo, SiteSettings}

  @doc """
  Returns the list of users.

  ## Examples

      iex> list_users()
      [%User{}, ...]

  """
  def list_users do
    Repo.all(User)
  end

  @doc """
  Gets a single user.

  Raises `Ecto.NoResultsError` if the User does not exist.

  ## Examples

      iex> get_user!(123)
      %User{}

      iex> get_user!(456)
      ** (Ecto.NoResultsError)

  """
  def get_user!(id), do: Repo.get!(User, id)

  @doc """
  Gets a single user, or nil if it does not exist.
  """
  def get_user(id), do: Repo.get(User, id)

  @doc """
  The user named `username`, in any case ("Alice" and "alice" are the same
  name; see `User.unique_username/1`), deleted or not; nil if none.
  """
  def get_user_by_username(username) when is_binary(username) do
    Repo.one(where(User, [u], fragment("lower(?)", u.username) == ^String.downcase(username)))
  end

  @doc """
  The users with the given usernames (any case), as a map from each given
  name to its user. Deleted accounts can't be mentioned or messaged.
  """
  def users_by_username([]), do: %{}

  def users_by_username(names) do
    # Postgres refuses NUL and invalid UTF-8, and no username has them.
    names = Enum.filter(names, &(String.valid?(&1) and not String.contains?(&1, <<0>>)))
    if names == [], do: %{}, else: find_by_username(names)
  end

  defp find_by_username(names) do
    by_lower =
      User
      |> where([u], fragment("lower(?)", u.username) in ^Enum.map(names, &String.downcase/1))
      |> where([u], is_nil(u.deleted_at))
      |> Repo.all()
      |> Map.new(&{String.downcase(&1.username), &1})

    for name <- names, user = by_lower[String.downcase(name)], into: %{}, do: {name, user}
  end

  @doc "Up to `limit` users whose username starts with `prefix` (any case), shortest first."
  def search_usernames(prefix, limit \\ 6) do
    # Postgres can't take NUL or invalid UTF-8, and no username has them.
    if String.valid?(prefix) and not String.contains?(prefix, <<0>>),
      do: do_search_usernames(prefix, limit),
      else: []
  end

  defp do_search_usernames(prefix, limit) do
    pattern = String.replace(String.downcase(prefix), ~r/[\\%_]/, "\\\\\\0") <> "%"

    # `lower(username) LIKE` rather than ILIKE, so it can use the index.
    User
    |> where([u], like(fragment("lower(?)", u.username), ^pattern) and is_nil(u.deleted_at))
    |> order_by([u], asc: fragment("length(?)", u.username), asc: u.username)
    |> limit(^limit)
    |> Repo.all()
  end

  @doc "The user with the email address `email` (any case, also unique; see `User`), or nil."
  def get_user_by_email(email) when is_binary(email) do
    Repo.one(where(User, [u], fragment("lower(?)", u.email) == ^String.downcase(email)))
  end

  @doc """
  Creates a user.

  ## Examples

      iex> create_user(%{field: value})
      {:ok, %User{}}

      iex> create_user(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_user(attrs \\ %{}) do
    # Accounts created directly (by admins, scripts) are trusted: confirmed,
    # and past the new-user stage (see Firefly.TrustLevels).
    %User{confirmed_at: DateTime.utc_now(:second), trust_level: Map.get(attrs, :trust_level, 1)}
    |> User.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Registers a user with a username, email and password.

      iex> register_user(%{username: "ada", email: "ada@example.com", password: "s3cret-password"})
      {:ok, %User{}}
  """
  def register_user(attrs) do
    # Unconfirmed until they follow the emailed link (see EmailConfirmation).
    # Whether that's needed to post is the `require_email_confirmation`
    # setting's job (see `Firefly.Moderation.Posting`): `confirmed_at` only ever
    # means the address was proven.
    if registration_open?(),
      do: insert_registration(attrs, nil, false),
      else: {:error, :registration_closed}
  end

  @doc """
  `register_user/1` for someone redeeming an invite (see
  `Firefly.Accounts.Invites.register/2`, which checks registrations are
  allowed): `confirmed?` when the invite was emailed to the address.
  """
  def register_invited_user(attrs, confirmed?),
    do: insert_registration(attrs, if(confirmed?, do: DateTime.utc_now(:second)), true)

  # Screened addresses (see Firefly.Moderation.Screening) are refused like
  # any invalid field, so every registration form shows why.
  defp insert_registration(attrs, confirmed_at, invited?) do
    changeset =
      %User{confirmed_at: confirmed_at, approved: approved_on_signup?(invited?)}
      |> struct(new_member_defaults())
      |> User.registration_changeset(attrs)
      |> Firefly.Accounts.Passwords.validate_not_breached()

    case Screening.check_signup(Ecto.Changeset.get_field(changeset, :email)) do
      :ok ->
        changeset
        |> Repo.insert()
        |> tap_ok(&registered/1)

      {:error, reason} ->
        {:error, Ecto.Changeset.add_error(changeset, :email, Screening.message(reason))}
    end
  end

  defp registered(user) do
    :ok = Firefly.Notifications.Subscriptions.apply_category_defaults(user)
    Events.emit("user_registered", %{user: %{id: user.id, username: user.username}})
  end

  @doc """
  The preferences a new account starts with: the New members site
  settings (notification emails, private messages, keyboard shortcuts,
  browser notifications, and the notification levels of threads they
  start and reply to). Members change them in their settings.
  """
  def new_member_defaults do
    %{
      email_notifications: SiteSettings.get("default_email_notifications"),
      allow_private_messages: SiteSettings.get("default_allow_private_messages"),
      keyboard_shortcuts: SiteSettings.get("default_keyboard_shortcuts"),
      push_only_when_away: SiteSettings.get("default_push_only_when_away"),
      reply_level: SiteSettings.get("default_reply_level"),
      new_thread_level: SiteSettings.get("default_new_thread_level")
    }
  end

  @doc """
  Whether a new account starts approved: yes, unless the
  `must_approve_users` site setting is on and they weren't invited (an
  invitation is a member's approval). Staff approve the others at
  `/staff/users` (see `Firefly.Accounts.UserAdmin`).
  """
  def approved_on_signup?(invited?), do: invited? or not SiteSettings.get("must_approve_users")

  @doc """
  Whether anyone may create an account: the `allow_registrations` site
  setting is on and `invite_only` is off (invited people may join while
  only `allow_registrations` is on; see `Firefly.Accounts.Invites`).
  """
  def registration_open?,
    do: SiteSettings.get("allow_registrations") and not SiteSettings.get("invite_only")

  @doc "A changeset for the registration form."
  def change_registration(%User{} = user \\ %User{}, attrs \\ %{}) do
    User.registration_changeset(user, attrs)
  end

  @doc """
  Updates a user.

  ## Examples

      iex> update_user(user, %{field: new_value})
      {:ok, %User{}}

      iex> update_user(user, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_user(%User{} = user, attrs) do
    changeset = User.update_changeset(user, attrs)

    with {:ok, updated} <- Repo.update(changeset) do
      # What others read about the member: checked for spam (see
      # Firefly.Moderation.Akismet).
      if Enum.any?([:bio, :website, :location], &Map.has_key?(changeset.changes, &1)),
        do: :ok = Firefly.Moderation.Akismet.profile_updated(updated)

      {:ok, updated}
    end
  end

  @doc "Users with a password whose email matches (case-insensitively)."
  def list_password_users_by_email(email) when is_binary(email) do
    email = email |> String.trim() |> String.downcase()

    User
    |> where([u], fragment("lower(?)", u.email) == ^email and not is_nil(u.password_hash))
    |> Repo.all()
  end

  @doc """
  Sets a new password from a reset link. Following the emailed link proves the
  address, so it also confirms the email. Every session of the user ends, and
  their API keys are revoked.
  """
  def reset_user_password(%User{} = user, attrs) do
    changeset =
      user
      |> User.password_changeset(attrs)
      |> Firefly.Accounts.Passwords.validate_not_breached()

    changeset =
      if User.confirmed?(user),
        do: changeset,
        else: Ecto.Changeset.put_change(changeset, :confirmed_at, DateTime.utc_now(:second))

    with {:ok, user} <- Repo.update(changeset) do
      Firefly.Security.record("password.reset", user)
      # Whoever knew the old password is signed out, and loses any key they made.
      Firefly.Accounts.UserSessions.revoke_all(user, nil, %{reason: "password reset"})

      user
      |> Firefly.Accounts.ApiKeys.list()
      |> Enum.each(&Firefly.Accounts.ApiKeys.revoke(&1, user))

      {:ok, user}
    end
  end

  def update_preferences(%User{} = user, attrs) do
    user |> User.preferences_changeset(attrs) |> Repo.update()
  end

  @doc "Marks the user's email address as confirmed."
  def confirm_user(%User{} = user) do
    if User.confirmed?(user),
      do: {:ok, user},
      else: user |> User.confirm_changeset() |> Repo.update()
  end

  @doc """
  Deletes a User.

  ## Examples

      iex> delete_user(user)
      {:ok, %User{}}

      iex> delete_user(user)
      {:error, %Ecto.Changeset{}}

  """
  def delete_user(%User{} = user) do
    Repo.delete(user)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking user changes.

  ## Examples

      iex> change_user(user)
      %Ecto.Changeset{source: %User{}}

  """
  def change_user(%User{} = user) do
    User.changeset(user, %{})
  end

  @doc """
  Logs in with a username and password. Unknown usernames and accounts
  without a password (social logins) fail the same way as a wrong
  password.
  """
  def authenticate_by_password(username, password)
      when is_binary(username) and is_binary(password) do
    case get_user_by_username(username) do
      %User{password_hash: hash} = user when is_binary(hash) ->
        if Bcrypt.verify_pass(password, hash), do: {:ok, user}, else: login_error()

      _ ->
        Bcrypt.no_user_verify()
        login_error()
    end
  end

  def authenticate_by_password(_username, _password), do: login_error()

  defp login_error, do: {:error, "No user found with that username or password"}

  @doc "When `user` last had a page open (see `Firefly.Accounts.Visits`), or nil."
  def user_last_seen(%User{last_seen_at: at}), do: at

  @doc "Whether `user` has the admin role."
  def admin?(%User{} = user), do: "admin" in role_names(user)

  @doc """
  Whether `user` has the moderator role: staff who handle the review
  queue, flags, penalties and new accounts, but not the site's
  configuration (see `Firefly.Discussion.Policy`).
  """
  def moderator?(%User{} = user), do: "moderator" in role_names(user)

  @doc "Whether `user` is staff: an admin or a moderator."
  def staff?(%User{} = user), do: Enum.any?(role_names(user), &(&1 in ~w(admin moderator)))

  defp role_names(user),
    do: user |> Repo.preload(:roles) |> Map.fetch!(:roles) |> Enum.map(& &1.name)

  defp tap_ok({:ok, value} = result, fun) do
    fun.(value)
    result
  end

  defp tap_ok(result, _fun), do: result
end
