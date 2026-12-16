defmodule Shipshit.SocketClient do
  @moduledoc """
  A client of the CLI's socket for tests, speaking the line-JSON protocol as the Rust CLI does.
  """

  @doc "A short, fresh directory for a socket (a socket path may be about 100 bytes at most)."
  @spec runtime_dir!() :: Path.t()
  def runtime_dir! do
    dir = Path.join(System.tmp_dir!(), "shs-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf(dir) end)
    dir
  end

  @doc "Sends `request` (a map, to which the current version is added) and reads the one reply."
  @spec call(Path.t(), map()) :: map()
  def call(runtime_dir, request) do
    {:ok, socket} = connect(runtime_dir)
    send_line(socket, Map.put_new(request, "v", Shipshit.Socket.version()))
    line = read_line(socket, "")
    :gen_tcp.close(socket)
    Jason.decode!(line)
  end

  @doc "Reads up to the newline: a reply is one line, and may be longer than one packet."
  @spec read_line(:gen_tcp.socket(), binary()) :: binary()
  def read_line(socket, buffer) do
    case String.split(buffer, "\n", parts: 2) do
      [line, _rest] ->
        line

      [_incomplete] ->
        {:ok, data} = :gen_tcp.recv(socket, 0, 5_000)
        read_line(socket, buffer <> data)
    end
  end

  @doc "Connects to the socket in `runtime_dir`."
  @spec connect(Path.t()) :: {:ok, :gen_tcp.socket()} | {:error, term()}
  def connect(runtime_dir) do
    path = Shipshit.RuntimeDir.socket_path(runtime_dir)
    :gen_tcp.connect({:local, String.to_charlist(path)}, 0, [:binary, active: false], 1_000)
  end

  @doc "Writes one line of JSON."
  @spec send_line(:gen_tcp.socket(), map()) :: :ok
  def send_line(socket, map),
    do: :ok = :gen_tcp.send(socket, [Jason.encode_to_iodata!(map), "\n"])
end
