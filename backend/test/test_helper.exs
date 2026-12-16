# The runner is slower than the default 100 ms.
# The end-to-end tests build the binary and the release; `mix test --include e2e` runs them.
ExUnit.start(assert_receive_timeout: 2_000, exclude: [:e2e])

{:ok, _fake_forge} = Shipshit.Forge.Fake.start_link([])

# The test env's state, database included, lives in a throwaway directory (config/test.exs).
ExUnit.after_suite(fn _ -> File.rm_rf!(Shipshit.StateDir.path()) end)
