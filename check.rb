require "json"
require_relative "ruby_email_rfc_5322_regexp"

patterns = { "addr" => EMAIL }
failed = false
rows = 0
STDIN.set_encoding("UTF-8")
STDIN.each_line(chomp: true) do |line|
  rows += 1
  sign, mode, *fields = line.split("\t", -1)
  raise "invalid row #{rows}" unless %w[+ -].include?(sign) &&
    (fields.size == 1 || (sign == "+" && fields.size == 4))
  input, *expected = fields.map.with_index do |field, i|
    next nil if i == 3 && field == "null"
    # JSON 2.9 accepts unknown backslash escapes. Check the string token too.
    raise "invalid row #{rows}" unless field.match?(/\A"(?:[^"\\\x00-\x1f]|\\["\\\/bfnrtu])*+"\z/)
    JSON.parse(field).tap { |s| raise "invalid UTF-8" unless s.valid_encoding? }
  end
  re = patterns[mode] ||= RFC5322.pattern(mode)
  match = re.match(input)
  ok = (sign == "+") == !!match
  if ok && !expected.empty?
    ok = match.values_at(:local_part, :domain, :display_name) == expected &&
         match[:addr_spec] == "#{expected[0]}@#{expected[1]}"
  end
  puts "#{ok ? 'ok' : 'FAIL'} #{rows}"
  failed ||= !ok
end
abort "empty corpus" if rows.zero?
exit(failed ? 1 : 0)
