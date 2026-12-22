defmodule FireflyWeb.SocketsTest do
  use ExUnit.Case, async: true

  test "LiveView's is the only socket, so there's no anonymous one" do
    assert [{"/live", Phoenix.LiveView.Socket, _opts}] = FireflyWeb.Endpoint.__sockets__()
  end
end
