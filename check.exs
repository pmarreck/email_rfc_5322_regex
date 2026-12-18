Code.require_file("rfc5322.ex", __DIR__)

defmodule Check do
  def row(line, patterns) do
    [sign, profile, subject | fields] =
      line |> String.replace_suffix("\n", "") |> :binary.split("\t", [:global])

    input = string!(subject)
    re = patterns |> Map.fetch!(String.to_existing_atom(profile)) |> Regex.re_pattern()
    names = [:addr_spec, :local_part, :domain, :display_name]

    expected =
      case {sign, fields} do
        {"-", []} ->
          :nomatch

        {"+", []} ->
          :match

        {"+", [local, domain, display]} ->
          local = string!(local)
          domain = string!(domain)
          name = if display == "null", do: nil, else: string!(display)
          [local <> "@" <> domain, local, domain, name]
      end

    case :re.run(input, re, [:report_errors, {:capture, names, :index}]) do
      :nomatch ->
        expected == :nomatch

      {:match, _} when expected == :match ->
        true

      {:match, spans} ->
        actual =
          Enum.map(spans, fn
            {-1, 0} -> nil
            {start, length} -> binary_part(input, start, length)
          end)

        actual == expected

      {:error, reason} ->
        raise "regex failed: #{inspect(reason)}"
    end
  end

  defp string!(<<"\"", _::binary>> = token) do
    true = :binary.last(token) == ?"
    JSON.decode!(token)
  end
end

patterns = RFC5322.compile!()
# Read bytes verbatim. JSON.decode! handles UTF-8 and rejects malformed input.
:ok = :io.setopts(:standard_io, encoding: :latin1)

{count, failed} =
  IO.binstream(:stdio, :line)
  |> Enum.reduce({0, false}, fn line, {n, failed} ->
    ok = Check.row(line, patterns)
    IO.puts("#{if ok, do: "ok", else: "FAIL"} #{n + 1}")
    {n + 1, failed or not ok}
  end)

if count == 0, do: raise("empty corpus")
if failed, do: System.halt(1)
