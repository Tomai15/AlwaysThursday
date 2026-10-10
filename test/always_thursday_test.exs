defmodule AlwaysThursdayTest do
  use ExUnit.Case
  doctest AlwaysThursday

  test "greets the world" do
    assert AlwaysThursday.hello() == :world
  end
end
