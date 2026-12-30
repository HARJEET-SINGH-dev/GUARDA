defmodule Guarda.Provider.MongoTest do
  use ExUnit.Case, async: true

  import Guarda.Provider.Mongo, only: [find_args: 2]

  @filter %{"species" => "cow"}

  test "reads string keys, as in a JSON body, like atom keys" do
    json = %{"collection" => "animals", "filter" => @filter, "limit" => 5}
    assert find_args(json, %{}) == {"animals", @filter, 5}

    atoms = %{collection: "animals", filter: @filter, limit: 5}
    assert find_args(atoms, %{}) == {"animals", @filter, 5}
  end

  test "each key is optional" do
    assert find_args(%{}, %{}) == {"records", %{}, 1000}
    assert find_args(%{"collection" => "animals"}, %{}) == {"animals", %{}, 1000}
    assert find_args(%{"filter" => @filter}, %{}) == {"records", @filter, 1000}
  end

  test "the limit of the query wins over the limit of the provider" do
    assert {_, _, 5} = find_args(%{"limit" => 5}, %{query_limit: 20})
    assert {_, _, 20} = find_args(%{"limit" => nil}, %{query_limit: 20})
    assert {_, _, 20} = find_args(%{}, %{query_limit: 20})
  end

  test "keys are case-sensitive and unknown keys are ignored" do
    assert find_args(%{"Collection" => "animals", "skip" => 1}, %{}) == {"records", %{}, 1000}
  end
end
