defmodule Reach.Effects.CacheTest do
  use ExUnit.Case, async: false

  alias Reach.Effects.Cache

  @tables [:reach_classify_cache, :reach_dependency_effect_cache]
  @concurrent_workers 16

  setup do
    if pid = Process.whereis(Cache), do: GenServer.stop(pid)
    :ok
  end

  test "caches outlive the analysis worker that initializes them" do
    worker =
      Task.async(fn ->
        :ok = Reach.Effects.ensure_cache()

        for table <- @tables do
          :ets.insert(table, {:worker_result, :pure})
          {table, :ets.info(table, :owner)}
        end
      end)

    for {table, owner} <- Task.await(worker) do
      refute owner == worker.pid
      assert Process.alive?(owner)
      assert :ets.lookup(table, :worker_result) == [{:worker_result, :pure}]
    end
  end

  @tag :tmp_dir
  test "typespecs added by a recompile are used in the same VM", %{tmp_dir: tmp_dir} do
    module = :"Elixir.Reach.Effects.CacheTest.Reloaded#{System.unique_integer([:positive])}"
    on_exit(fn -> :code.del_path(String.to_charlist(tmp_dir)) end)

    # apply/3 keeps g/1 unknown unless its typespec says otherwise.
    load_module(module, tmp_dir, """
    @spec f() :: map()
    def f, do: %{}
    def g(x), do: apply(x, :run, [])
    """)

    assert Reach.Effects.classify(remote_call(module, :f, 0), []) == :pure

    load_module(module, tmp_dir, """
    @spec f() :: map()
    def f, do: %{}
    @spec g(term()) :: map()
    def g(x), do: apply(x, :run, [])
    """)

    assert Reach.Effects.classify(remote_call(module, :g, 1), []) == :pure
  end

  defp load_module(module, dir, body) do
    source = "defmodule #{inspect(module)} do\n#{body}\nend"

    # Typespecs are read from debug info, which test runs may compile without.
    previous = Code.get_compiler_option(:debug_info)
    Code.put_compiler_option(:debug_info, true)

    [{^module, binary}] =
      try do
        Code.compile_string(source)
      after
        Code.put_compiler_option(:debug_info, previous)
      end

    path = Path.join(dir, "#{module}.beam")
    File.write!(path, binary)
    :code.add_patha(String.to_charlist(dir), :nocache)
    :code.purge(module)
    :code.delete(module)
    {:module, ^module} = :code.load_abs(String.to_charlist(Path.rootname(path)))
  end

  defp remote_call(module, function, arity) do
    %Reach.IR.Node{
      id: 0,
      type: :call,
      meta: %{module: module, function: function, arity: arity, kind: :remote}
    }
  end

  test "concurrent first callers share an initialized cache owner" do
    results =
      1..@concurrent_workers
      |> Task.async_stream(
        fn index ->
          :ok = Cache.ensure_started()
          :ets.insert(:reach_dependency_effect_cache, {index, :pure})
          :ets.info(:reach_dependency_effect_cache, :owner)
        end,
        max_concurrency: @concurrent_workers
      )
      |> Enum.map(fn {:ok, owner} -> owner end)

    assert [owner] = Enum.uniq(results)
    assert Process.alive?(owner)
    assert :ets.info(:reach_dependency_effect_cache, :size) == @concurrent_workers
  end
end
