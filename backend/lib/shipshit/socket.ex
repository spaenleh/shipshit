defmodule Shipshit.Socket do
  @moduledoc """
  The local channel the `shipshit` CLI reaches the app through (ADR 0002): a unix socket speaking
  line-delimited JSON, one request per connection, each answered by one reply.

  ```jsonc
  {"v":1,"op":"first"}                       // client -> app
  {"v":1,"ok":{"merge_requests":[...]}}      // app -> client
  {"v":1,"err":{"code":"no_group","message":"..."}}
  ```

  The ops are `map`, `first`, `moves` (optional `person`), `mr` (`id`), `refresh`, `watch`
  (`host`, `path`), `show` (raise the Window), `shell` (the shell attaches; see
  `Shipshit.Socket.ShellLink`) and the update reports (`Shipshit.Updates`). `Shipshit.Mapping.Report`
  builds what the read ops answer.

  This supervisor owns the listener (`Shipshit.Socket.Listener`) and the processes that serve
  each connection (`Shipshit.Socket.Connection`).

  Options: `:runtime_dir` (required), the directory the socket file is in.
  """

  use Supervisor

  @typedoc "The protocol's version. Bumped on any incompatible change."
  @type version :: pos_integer()

  @version 1

  @doc "The protocol version this backend speaks."
  @spec version() :: version()
  def version, do: @version

  @doc "Starts the socket's supervisor; fails when another backend already serves the socket."
  @spec start_link(keyword()) :: Supervisor.on_start()
  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts)

  @impl Supervisor
  def init(opts) do
    runtime_dir = Keyword.fetch!(opts, :runtime_dir)

    children = [
      {Task.Supervisor, name: Shipshit.Socket.Connections},
      {Shipshit.Socket.Listener, runtime_dir: runtime_dir}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
