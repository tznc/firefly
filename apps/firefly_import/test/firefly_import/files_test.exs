defmodule FireflyImport.FilesTest do
  # Not async: it changes the application's environment.
  use ExUnit.Case, async: false

  alias Firefly.AI.FakeProvider
  alias Firefly.Plugins.HTTP
  alias FireflyImport.{Pipeline, Source}

  @fixtures Path.expand("../fixtures", __DIR__)

  defp allow_private(value) do
    previous = Application.get_env(:firefly, HTTP, [])
    Application.put_env(:firefly, HTTP, allow_private: value)
    on_exit(fn -> Application.put_env(:firefly, HTTP, previous) end)
  end

  test "downloads come from public addresses only, without following redirects" do
    test = self()

    url =
      FakeProvider.start(fn conn ->
        send(test, {:requested, conn.request_path, conn.host})

        case conn.request_path do
          "/file" ->
            Plug.Conn.send_resp(conn, 200, "data")

          _moved ->
            conn |> Plug.Conn.put_resp_header("location", "/file") |> Plug.Conn.send_resp(302, "")
        end
      end)

    allow_private(false)
    assert {:error, message} = Pipeline.file_data(%{url: url <> "/file"})
    assert message =~ "private address"
    refute_received {:requested, _, _}

    allow_private(true)
    assert {:ok, "data"} = Pipeline.file_data(%{url: url <> "/file"})
    assert_received {:requested, "/file", host}
    assert host == URI.parse(url).host

    assert {:error, message} = Pipeline.file_data(%{url: url <> "/moved"})
    assert message =~ "302"
    refute_received {:requested, "/file", _}
  end

  test "a source's files are read from its own directory only" do
    root = Path.join(@fixtures, "discord")
    logo = Path.join(root, "media/logo.png")

    assert Source.file_path(root, "media/logo.png") == logo
    assert Source.file_path(root, "../media/logo.png", Path.join(root, "channels")) == logo
    assert Source.file_path(root, logo) == logo

    for path <- ["../slack/users.json", "/etc/passwd", "media/../../slack/users.json"],
        do: refute(Source.file_path(root, path))

    assert {:error, message} = Pipeline.file_data(%{path: Source.file_path(root, "/etc/passwd")})
    assert message =~ "outside"
  end

  @tag :tmp_dir
  test "a link leading out of the directory isn't followed", %{tmp_dir: dir} do
    File.ln_s!("/etc/passwd", Path.join(dir, "logo.png"))
    refute Source.file_path(dir, "logo.png")
  end

  @tag :tmp_dir
  test "an export's attachment can't name a file elsewhere", %{tmp_dir: dir} do
    File.write!(
      Path.join(dir, "general.json"),
      Jason.encode!(%{
        channel: %{id: "c", name: "general", type: "GuildTextChat"},
        messages: [
          %{
            id: "m",
            type: "Default",
            timestamp: "2020-01-01T00:00:00+00:00",
            content: "hi",
            author: %{id: "u", name: "ann"},
            attachments: [
              %{id: "a", url: "../../../../../../../../etc/passwd", fileName: "a.txt"}
            ]
          }
        ]
      })
    )

    source = FireflyImport.Sources.Discord
    {:ok, state} = source.open(path: dir)
    assert [%{path: nil}] = state |> source.stream(:uploads) |> Enum.to_list()
  end
end
