defmodule Shipshit.Socket.Connection do
  @moduledoc """
  Serves one CLI connection: reads its one request, calls the `Shipshit.Watching` domain and
  writes the reply. The shell's `shell` request is the one that stays open (see
  `Shipshit.Socket.ShellLink`).
  """

  alias Shipshit.Mapping.Report
  alias Shipshit.Shell
  alias Shipshit.Socket
  alias Shipshit.Socket.ShellLink
  alias Shipshit.Watching

  @version Socket.version()

  # A CLI sends its request the moment it connects; one that doesn't is not a CLI.
  @request_timeout 10_000

  @typep reply :: {:ok, map()} | {:error, atom(), String.t()}

  @doc "Serves `socket`, which this process owns, and closes it."
  @spec serve(:gen_tcp.socket()) :: :ok
  def serve(socket) do
    case read_line(socket, "") do
      {:ok, line, _rest} -> line |> decode() |> dispatch(socket)
      {:error, _closed_or_silent} -> :ok
    end

    :gen_tcp.close(socket)
    :ok
  end

  defp decode(line) do
    case Jason.decode(line) do
      {:ok, %{"v" => version} = request} when version == @version ->
        {:ok, request}

      # Checked before the body, whose shape may differ between versions.
      {:ok, _other_version} ->
        {:error, :version, "this shipshit speaks protocol #{@version}; restart shipshit"}

      {:error, error} ->
        {:error, :bad_request, "can't read the request: #{Exception.message(error)}"}
    end
  end

  defp dispatch({:ok, %{"op" => "shell"} = request}, socket), do: ShellLink.serve(request, socket)
  defp dispatch({:ok, request}, socket), do: send_reply(socket, answer(request))
  defp dispatch({:error, code, message}, socket), do: send_reply(socket, {:error, code, message})

  @spec answer(map()) :: reply()
  # Raising the Window is the shell's. A backend without one (headless) has none to raise, which
  # the launch has no use to hear.
  defp answer(%{"op" => "show"} = request) do
    _ = Shell.request(%{event: "show", activation_token: request["activation_token"]})
    {:ok, %{}}
  end

  defp answer(%{"op" => op} = request)
       when op in ["update_available", "update_installed", "update_failed"],
       do: ShellLink.report(request)

  defp answer(%{"op" => "map"}), do: read(&Report.map/1)
  defp answer(%{"op" => "first"}), do: read(&Report.first/1)

  defp answer(%{"op" => "moves"} = request) do
    case request["person"] do
      person when is_nil(person) or is_binary(person) -> read(&Report.moves(&1, person))
      _other -> {:error, :bad_request, "`person` is a username"}
    end
  end

  defp answer(%{"op" => "mr", "id" => id}) when is_binary(id) do
    read(fn snapshot ->
      Report.show(snapshot, id) || {:not_found, id}
    end)
  end

  defp answer(%{"op" => "mr"}),
    do: {:error, :bad_request, "`mr` needs an `id` such as `backend!34`"}

  defp answer(%{"op" => "refresh"}) do
    case Watching.refresh_group() do
      {:ok, group} -> {:ok, Report.group(group)}
      {:error, {:no_access, message}} -> {:error, :no_access, message}
      {:error, message} -> {:error, error_code(message), message}
    end
  end

  defp answer(%{"op" => "watch", "host" => host, "path" => path})
       when is_binary(host) and is_binary(path) do
    case Watching.watch(host, path) do
      {:ok, group} -> {:ok, Report.group(group)}
      {:error, error} -> {:error, :failed, Exception.message(error)}
    end
  end

  defp answer(%{"op" => "watch"}),
    do: {:error, :bad_request, "`watch` needs a `host` and a `path`"}

  defp answer(%{"op" => op}), do: {:error, :bad_request, "unknown request `#{op}`"}
  defp answer(_request), do: {:error, :bad_request, "the request has no `op`"}

  defp error_code("no group is watched yet" <> _), do: :no_group
  defp error_code(_message), do: :failed

  # Runs a read against the snapshot, or says there is no Group.
  defp read(fun) do
    case Watching.current_snapshot() do
      nil ->
        {:error, :no_group, "no group is watched yet; run `shipshit watch <host> <group>` first"}

      snapshot ->
        case fun.(snapshot) do
          {:not_found, id} ->
            {:error, :not_found, "no merge request or base branch #{id} in the last refresh"}

          report ->
            {:ok, report}
        end
    end
  end

  # --- wire ---

  # Raw reads, split on the newline here: a packet mode would cut a long line at its buffer size.
  defp read_line(socket, buffer) do
    case String.split(buffer, "\n", parts: 2) do
      [line, rest] ->
        {:ok, line, rest}

      [_incomplete] ->
        case :gen_tcp.recv(socket, 0, @request_timeout) do
          {:ok, data} -> read_line(socket, buffer <> data)
          {:error, _} = error -> error
        end
    end
  end

  defp send_reply(socket, {:ok, body}), do: write(socket, %{v: @version, ok: body})

  defp send_reply(socket, {:error, code, message}),
    do: write(socket, %{v: @version, err: %{code: code, message: message}})

  # The CLI may have gone away while waiting; nothing to do about it.
  defp write(socket, map) do
    case :gen_tcp.send(socket, [Jason.encode_to_iodata!(map), "\n"]) do
      :ok -> :ok
      {:error, _closed} -> :hung_up
    end
  end
end
