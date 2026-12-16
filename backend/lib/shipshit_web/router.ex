defmodule ShipshitWeb.Router do
  use ShipshitWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ShipshitWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/", ShipshitWeb do
    pipe_through :browser

    live "/", MapLive
    live "/settings", SettingsLive
  end
end
