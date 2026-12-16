defmodule ShipshitWeb.ConnCase do
  @moduledoc """
  The test case for tests that go through the web endpoint: `Phoenix.ConnTest` and
  `Phoenix.LiveViewTest`, over the real database (see `Shipshit.DataCase`).
  """

  use ExUnit.CaseTemplate

  alias Shipshit.Forge.Fake

  using do
    quote do
      @endpoint ShipshitWeb.Endpoint

      use ShipshitWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import Phoenix.LiveViewTest
    end
  end

  setup do
    Shipshit.DataCase.empty_tables()
    Fake.reset()
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
