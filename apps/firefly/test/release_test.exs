defmodule Firefly.ReleaseTest do
  use Firefly.DataCase, async: false

  import ExUnit.CaptureIO

  alias Firefly.{Accounts, Release}
  alias Firefly.Accounts.User

  describe "create_admin/2" do
    test "makes an admin who can log in with the printed password" do
      output = capture_io(fn -> Release.create_admin("ada", "ada@example.com") end)

      assert [_, password] = Regex.run(~r/^Password: (\S+)$/m, output)
      assert {:ok, user} = Accounts.authenticate_by_password("ada", password)
      assert user.email == "ada@example.com"
      assert User.confirmed?(user)
      assert Accounts.admin?(user)
    end

    test "refuses invalid details, and leaves no account behind" do
      assert_raise ArgumentError, ~r/email must be a valid email/, fn ->
        Release.create_admin("ada", "not-an-email")
      end

      assert Accounts.get_user_by_username("ada") == nil
    end
  end

  test "the development seeds run, and make an admin who can log in" do
    capture_io(fn ->
      Code.eval_file(Application.app_dir(:firefly, "priv/repo/seeds.exs"))
    end)

    assert {:ok, admin} = Accounts.authenticate_by_password("admin", "password")
    assert Accounts.admin?(admin)
  end
end
