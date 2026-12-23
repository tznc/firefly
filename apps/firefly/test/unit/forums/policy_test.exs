defmodule Firefly.Discussion.PolicyTest do
  use Firefly.DataCase

  alias Firefly.{Accounts, Discussion, Groups}
  alias Firefly.Accounts.User
  alias Firefly.Discussion.Policy

  @alice %User{id: 1}
  @bob %User{id: 2}

  describe ":edit_user" do
    test "when current_user is some other user" do
      assert {:error, :unauthorized} = Policy.authorize(:edit_user, @alice, %{user: @bob})
    end

    test "when current_user is the user in question" do
      assert :ok = Policy.authorize(:edit_user, @alice, %{user: @alice})
    end

    test "when current_user is nil" do
      assert {:error, :unauthenticated} = Policy.authorize(:edit_user, nil, %{user: @bob})
    end
  end

  setup do
    {:ok, author} = Accounts.create_user(%{username: "author", name: "A", email: "a@example.com"})
    {:ok, member} = Accounts.create_user(%{username: "member", name: "M", email: "m@example.com"})
    {:ok, admin} = Accounts.create_user(%{username: "admin", name: "Ad", email: "ad@example.com"})
    {:ok, role} = Groups.create_role("admin")
    {:ok, _} = Groups.add_role(admin, role)
    {:ok, category} = Discussion.create_category(%{title: "Elixir"})
    {:ok, thread} = Discussion.create_thread(category, author, %{title: "T", body: "B"})
    {:ok, _} = Discussion.create_post(thread, member, %{body: "reply"})

    {:ok, author: author, member: member, admin: admin, thread: thread, category: category}
  end

  test ":manage_category is for admins", %{member: member, admin: admin} do
    assert :ok = Policy.authorize(:manage_category, admin, %{})
    assert {:error, :unauthorized} = Policy.authorize(:manage_category, member, %{})
    assert {:error, :unauthenticated} = Policy.authorize(:manage_category, nil, %{})
  end

  test "threads can be changed by their author and admins", ctx do
    assert :ok = Policy.authorize(:update_thread, ctx.author, ctx.thread)
    assert :ok = Policy.authorize(:update_thread, ctx.admin, ctx.thread)
    # Replying to a thread doesn't make you its author
    assert {:error, :unauthorized} = Policy.authorize(:update_thread, ctx.member, ctx.thread)
    assert {:error, :unauthenticated} = Policy.authorize(:update_thread, nil, ctx.thread)
  end

  test "authors delete their threads until someone else posts in them; admins always", ctx do
    {:ok, own} = Discussion.create_thread(ctx.category, ctx.author, %{title: "Mine", body: "B"})
    assert :ok = Policy.authorize(:delete_thread, ctx.author, own)
    {:ok, _} = Discussion.create_post(own, ctx.author, %{body: "More"})
    assert :ok = Policy.authorize(:delete_thread, ctx.author, own)
    assert {:error, :unauthorized} = Policy.authorize(:delete_thread, ctx.member, own)
    assert {:error, :unauthenticated} = Policy.authorize(:delete_thread, nil, own)

    {:ok, reply} = Discussion.create_post(own, ctx.member, %{body: "reply"})
    assert {:error, :unauthorized} = Policy.authorize(:delete_thread, ctx.author, own)
    assert :ok = Policy.authorize(:delete_thread, ctx.admin, own)

    # A deleted reply can still be restored by staff.
    {:ok, _} = Discussion.delete_post(reply, ctx.member)
    assert {:error, :unauthorized} = Policy.authorize(:delete_thread, ctx.author, own)
  end
end
