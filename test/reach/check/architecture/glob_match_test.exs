defmodule Reach.Check.Architecture.GlobMatchTest do
  use ExUnit.Case, async: true

  alias Reach.Check.Architecture

  test "a single star stays within one path segment" do
    assert Architecture.glob_match?("lib/app/user.ex", "lib/app/*.ex")
    refute Architecture.glob_match?("lib/app/accounts/user.ex", "lib/app/*.ex")
  end

  test "a double star crosses path segments" do
    assert Architecture.glob_match?("lib/app/accounts/user.ex", "lib/**/user.ex")
    assert Architecture.glob_match?("lib/app/accounts/user.ex", "**")
  end

  test "regex characters in a pattern match literally" do
    assert Architecture.glob_match?("App.Repo.all/2", "App.Repo.all/2")
    refute Architecture.glob_match?("AppXRepo.all/2", "App.Repo.all/2")
    assert Architecture.glob_match?("App.Repo.all/2", "App.Repo.*/2")
  end

  test "the whole value must match" do
    refute Architecture.glob_match?("App.Repo.all/2", "Repo.*")
    refute Architecture.glob_match?("lib/app/user.ex.bak", "lib/app/*.ex")
  end

  test "a pattern gives the same answers once it is cached" do
    pattern = "lib/#{System.unique_integer([:positive])}/*.ex"
    value = String.replace(pattern, "*", "user")

    results = for _ <- 1..3, do: Architecture.glob_match?(value, pattern)

    assert results == [true, true, true]
    refute Architecture.glob_match?(value <> "x", pattern)
  end
end
