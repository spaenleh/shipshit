defmodule ShipshitWeb.Layouts do
  @moduledoc """
  The page layouts of the Window.
  """
  use ShipshitWeb, :html

  embed_templates "layouts/*"

  @doc "The layout of the Window's pages: the update notice above the page."
  @spec window(map()) :: Phoenix.LiveView.Rendered.t()
  def window(assigns) do
    ~H"""
    <ShipshitWeb.UpdateNotice.notice notice={@update_notice} error={@update_error} />
    {@inner_content}
    """
  end
end
