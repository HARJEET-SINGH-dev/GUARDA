defmodule Guarda.Federation.JoinTest do
  # Starts providers under the global supervisor and writes to the audit log, so not async.
  use ExUnit.Case, async: false

  alias Guarda.Federation.Join

  # Answers every query with the data in its config.
  defmodule Source do
    use GenServer
    def start_link(config), do: GenServer.start_link(__MODULE__, config)
    @impl true
    def init(config), do: {:ok, config}
    @impl true
    def handle_call({:execute_query, _query}, _from, config) do
      {:reply, {:ok, %{data: config.data}}, config}
    end
  end

  @animals %{columns: ["id", "name"], rows: [[1, "cow"], [2, "dog"], [nil, "unknown"]]}
  @tests %{
    columns: ["animal_id", "result"],
    rows: [[1, "neg"], [1, "pos"], [3, "neg"], [nil, "pos"], [nil, "neg"]]
  }

  defp join(left, right, left_key, right_key, type \\ :inner) do
    side = fn data -> %{module: Source, config: %{data: data}, query: "q"} end
    Join.execute(side.(left), side.(right), %{left_key: left_key, right_key: right_key}, type)
  end

  defp pairs({:ok, result}) do
    assert result.result_count == length(result.rows)
    Enum.map(result.rows, &{&1["left.name"], &1["right.result"]})
  end

  describe "null keys" do
    test "match nothing in an inner join" do
      assert pairs(join(@animals, @tests, "id", "animal_id")) == [{"cow", "neg"}, {"cow", "pos"}]
    end

    test "keep their left row once in a left join" do
      assert pairs(join(@animals, @tests, "id", "animal_id", :left)) ==
               [{"cow", "neg"}, {"cow", "pos"}, {"dog", nil}, {"unknown", nil}]
    end

    test "keep their right row once in a right join" do
      assert pairs(join(@animals, @tests, "id", "animal_id", :right)) ==
               [{"cow", "neg"}, {"cow", "pos"}, {nil, "neg"}, {nil, "pos"}, {nil, "neg"}]
    end

    test "false, 0 and an empty string are values, not nulls" do
      for value <- [false, 0, ""] do
        left = %{columns: ["id", "name"], rows: [[value, "cow"]]}
        right = %{columns: ["animal_id", "result"], rows: [[value, "neg"]]}
        assert pairs(join(left, right, "id", "animal_id")) == [{"cow", "neg"}]
      end
    end
  end

  describe "a key that is not a column" do
    test "is an error on either side and in every join type" do
      for type <- [:inner, :left, :right] do
        assert {:error, left} = join(@animals, @tests, "ID", "animal_id", type)
        assert left =~ ~s("ID" is not a column of the left result. Its columns are: id, name)

        assert {:error, right} = join(@animals, @tests, "id", "animalId", type)
        assert right =~ ~s("animalId" is not a column of the right result)

        assert {:error, _} = join(@animals, @tests, "ID", "animalId", type)
      end
    end

    test "is an error when the query returned no rows" do
      assert {:error, _} = join(%{@animals | rows: []}, @tests, "ID", "animal_id")
    end

    test "is an error when the key is not a string" do
      for key <- [nil, 1, ["id"], %{"a" => 1}] do
        assert {:error, _} = join(@animals, @tests, key, key)
      end
    end
  end

  test "a query that returned no rows joins to nothing" do
    assert {:ok, %{rows: []}} = join(%{@animals | rows: []}, @tests, "id", "animal_id")
  end

  describe "MongoDB documents" do
    @docs %{documents: [%{"name" => "stray"}, %{"id" => 1, "name" => "cow"}, %{"id" => nil}]}

    test "without the key, or with a null in it, match nothing" do
      assert pairs(join(@docs, @tests, "id", "animal_id")) == [{"cow", "neg"}, {"cow", "pos"}]
    end

    test "match nothing when none of them has the key" do
      assert pairs(join(@docs, @tests, "parent_id", "animal_id")) == []
      assert {:ok, %{result_count: 3}} = join(@docs, @tests, "parent_id", "animal_id", :left)
      assert {:ok, %{result_count: 0}} = join(@docs, @docs, "parent_id", "parent_id")
    end

    test "do not hide a misspelled key on the SQL side" do
      assert {:error, _} = join(@docs, @tests, "id", "animalId")
    end

    test "may be empty" do
      assert {:ok, %{rows: []}} = join(%{documents: []}, @tests, "id", "animal_id")
      assert {:ok, %{result_count: 5}} = join(%{documents: []}, @tests, "id", "animal_id", :right)
    end
  end
end
