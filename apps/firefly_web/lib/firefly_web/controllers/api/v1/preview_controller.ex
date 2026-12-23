defmodule FireflyWeb.Api.V1.PreviewController do
  @moduledoc "`POST /api/v1/preview`: a post body (`post[body]`) rendered as the composer previews it."
  use FireflyWeb, :controller
  import FireflyWeb.Api.Helpers

  alias Firefly.Discussion.Post
  alias Firefly.Rendering.Markdown
  alias FireflyWeb.Api.Problem

  plug(:require_scope, "read")

  def create(conn, params) do
    case get_in(params, ["post", "body"]) || params["body"] do
      nil -> ok(conn, %{html: ""}, 201)
      body when is_binary(body) -> preview(conn, body, Post.max_body_length())
      _other -> invalid(conn, "is invalid")
    end
  end

  # Anyone may preview, and rendering costs more the longer the body.
  defp preview(conn, body, max) do
    if String.length(body) > max,
      do: invalid(conn, "should be at most #{max} character(s)"),
      else: ok(conn, %{html: Markdown.render(body, current_user(conn))}, 201)
  end

  defp invalid(conn, message),
    do: Problem.send(conn, 422, "The request has invalid fields.", %{errors: %{body: [message]}})
end
