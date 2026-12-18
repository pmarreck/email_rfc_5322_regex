defmodule RFC5322 do
  @moduledoc "Whole-input email patterns compiled from the shared RFC 5322 grammar."

  @external_resource Path.join(__DIR__, "email.regex")
  @source File.read!(@external_resource)

  @doc "Compile once at runtime and reuse the returned map across matches."
  def compile! do
    Map.new([:addr, :mailbox, :legacy, :app], fn profile ->
      {profile, Regex.compile!(source(profile), "xu")}
    end)
  end

  defp source(:addr), do: @source

  defp source(profile) do
    [before, rest] = String.split(@source, "(?<#{profile}>){0}")
    before <> "(?<#{profile}>){1}" <> rest
  end
end
