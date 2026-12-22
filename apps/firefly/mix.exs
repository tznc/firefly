defmodule Firefly.MixProject do
  use Mix.Project

  # The domain: data, contexts, jobs, email, authentication and the plugin
  # layer. It knows nothing of the web interface or the plugin sandbox.
  def project do
    [
      app: :firefly,
      version: "0.10.0",
      build_path: "../../_build",
      config_path: "../../config/config.exs",
      deps_path: "../../deps",
      lockfile: "../../mix.lock",
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      compilers: [:boundary] ++ Mix.compilers(),
      package: [licenses: ["Apache-2.0"], links: %{"tznc.dev" => "https://tznc.dev"}]
    ]
  end

  def application do
    [
      mod: {Firefly.Application, []},
      extra_applications: [:logger, :runtime_tools, :crypto, :eldap]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      # Enforces the contexts' public APIs at compile time (see the Firefly module).
      {:boundary, "~> 0.12.0", runtime: false},
      {:ecto_sql, "~> 3.14"},
      {:postgrex, "~> 0.22"},
      {:phoenix_pubsub, "~> 2.1"},
      # Connects the nodes of a deployment into one Erlang cluster, finding
      # them over Postgres LISTEN/NOTIFY (see Firefly.Cluster).
      {:libcluster, "~> 3.5"},
      {:libcluster_postgres, "~> 0.2.0"},
      {:plug_crypto, "~> 2.1"},
      # Encryption at rest for secrets in the database (see Firefly.Vault):
      # AES-256-GCM with tagged keys, so keys rotate without downtime.
      {:cloak, "~> 1.1"},
      {:cloak_ecto, "~> 1.3"},
      # Safe HTML for rendered posts, search excerpts and emails.
      {:phoenix_html, "~> 4.4"},
      {:jason, "~> 1.4"},
      # Events the domain emits for metrics and traces (see Firefly.Telemetry).
      {:telemetry, "~> 1.3"},
      # Trace spans around domain operations (see Firefly.Telemetry): the API
      # only, a no-op until the web app starts the SDK; and the AI client's
      # HTTP spans.
      {:opentelemetry_api, "~> 1.5"},
      {:opentelemetry_req, "~> 1.0"},
      # Background and scheduled jobs in PostgreSQL (see Firefly.Jobs), and
      # their trace context carried from the enqueuer into the job.
      {:oban, "~> 2.24"},
      {:opentelemetry_oban, "~> 1.2"},
      # ueberauth_google 0.12 pins `ueberauth ~> 0.10.0`; 0.11 only signs the
      # state cookie, inside Ueberauth's own helpers, which strategies just call.
      {:ueberauth, "~> 0.11.0", override: true},
      {:ueberauth_github, "~> 0.8"},
      {:ueberauth_google, "~> 0.12"},
      {:ueberauth_discord, "~> 0.7"},
      {:ueberauth_facebook, "~> 0.10"},
      {:ueberauth_apple, "~> 0.8.0"},
      {:ueberauth_identity, "~> 0.4"},
      # Two-factor authentication: TOTP codes, their QR codes, and WebAuthn
      # security keys and passkeys.
      {:nimble_totp, "~> 1.0"},
      {:eqrcode, "~> 0.2.1"},
      {:wax_, "~> 0.7.0"},
      {:mdex, "~> 0.15"},
      {:scrivener_ecto, "~> 3.1"},
      # Email (see Firefly.Mailer): Swoosh, with gen_smtp for SMTP (and the
      # MIME Amazon SES sends); its HTTP APIs (SendGrid, Mailgun, Postmark,
      # SES) go through Req, below.
      {:swoosh, "~> 1.29"},
      {:gen_smtp, "~> 1.3"},
      # The Mailgun adapter's form bodies.
      {:multipart, "~> 0.6.1"},
      {:ecto_autoslug_field, "~> 3.1"},
      {:bcrypt_elixir, "~> 3.3"},
      # Password strength (see Firefly.Accounts.Passwords).
      {:zxcvbn, "~> 0.3.0"},
      # The proof-of-work bot challenge (see Firefly.Security.Challenge).
      {:altcha, "~> 2.2"},
      {:exgravatar, "~> 2.0"},
      {:bodyguard, "~> 2.4"},
      {:html_sanitize_ex, "~> 1.5"},
      {:oembed, "~> 0.5"},
      {:lru_cache, "~> 0.1.3"},
      {:hammer, "~> 7.5"},
      # Plugins' outgoing HTTP requests (already used by oembed through httpoison).
      {:hackney, "~> 4.9"},
      # Uploaded images: auto-orient, strip metadata, downscale, thumbnails (libvips).
      {:image, "~> 0.72"},
      # AI providers' HTTP APIs (see Firefly.AI): timeouts, retries, streaming.
      {:req, "~> 0.7.5"},
      # SAML responses and metadata (see Firefly.Accounts.Auth.SAML): a parser
      # that makes no atoms and expands no external entities.
      {:saxy, "~> 1.7.0"},
      # Embeddings for semantic search, in a pgvector column.
      {:pgvector, "~> 0.4.2"},
      # Tests fake AI providers with a local HTTP server (see Firefly.AI.FakeProvider).
      {:bandit, "~> 1.14", only: :test},
      # Property-based and fuzz tests (see "Tests" in the README).
      {:stream_data, "~> 1.1", only: :test}
    ]
  end

  defp aliases do
    [
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      # The host database's `control` schema first (see Firefly.Control.Migrator).
      "ecto.migrate": ["firefly.control.migrate", "ecto.migrate"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"]
    ]
  end
end
