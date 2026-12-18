require "open3"
require "rbconfig"
require "json"
require_relative "ruby_email_rfc_5322_regexp"

def verify_ruby_cache
  raise "unexpected global EMAIL" if Object.const_defined?(:EMAIL, false)

  # Change the input on an isolated module without modifying files or global methods.
  api = RFC5322.clone
  source = RFC5322.pattern.source
  input = source
  reads = 0
  api.define_singleton_method(:read_source) do
    reads += 1
    input
  end
  api.reload!

  profiles = %i[addr mailbox legacy app]
  original = profiles.to_h { |name| [name, api.pattern(name)] }
  raise "default cache miss" unless api.pattern.equal?(original[:addr])
  input = "(?!)\n" + source
  original.each do |name, re|
    raise "expected frozen Regexp for #{name}" unless re.is_a?(Regexp) && re.frozen?
    raise "cache miss for #{name}" unless re.equal?(api.pattern(name)) && re.match?("a@b")
  end
  (profiles.map(&:to_s) + [:unknown]).each do |invalid|
    begin
      api.pattern(invalid)
      raise "accepted invalid profile #{invalid.inspect}"
    rescue ArgumentError
      # Only the four profile symbols are valid.
    end
  end
  raise "expected one source read" unless reads == 1

  api.reload!
  input = source
  raise "reload changed a caller's reference" unless original[:addr].match?("a@b")
  profiles.each do |name|
    re = api.pattern(name)
    raise "stale #{name}" if re.match?("a@b")
    raise "uncached #{name}" unless re.equal?(api.pattern(name))
  end
  raise "expected one read per reload" unless reads == 2

  # Invalid syntax should surface on first lookup, never during reload.
  input = "(\n" + source
  api.reload!
  begin
    api.pattern
    raise "accepted broken regex"
  rescue RegexpError
    # Expected.
  end
  input = source
  api.reload!
  raise "failed to recover" unless api.pattern.match?("a@b")
end

verify_ruby_cache
puts "Ruby cache and reload checks passed"

# Compare every receipt, including its position. A skipped row must be observable.
def verify(command, rows, result)
  out, err, status = Open3.capture3(*command, stdin_data: rows.join, rlimit_cpu: [10, 12])
  receipts = out.lines
  rows.each_with_index do |row, i|
    next if receipts[i] == "#{result} #{i + 1}\n"
    abort "#{command.last} row #{i + 1}: expected #{result}, got #{receipts[i].inspect}\n" \
          "#{row.byteslice(0, 180)}\n#{status} #{err}"
  end
  unless receipts.size == rows.size && status.exitstatus == (result == "ok" ? 0 : 1) && err.empty?
    abort "#{command.last} unexpected output or exit: #{status} #{err}"
  end
end

def example(positive, mode, subject)
  "#{positive ? '+' : '-'}\t#{mode}\t#{JSON.generate(subject)}\n"
end

# Sweep ASCII against the RFC character sets independently of the regex.
def boundaries
  (0..127).flat_map do |i|
    c = i.chr
    atom = (33..126).cover?(i) && !'()<>@,;:\".[]'.include?(c)
    [
      example(atom, "addr", "#{c}@example"),
      example(atom, "addr", "example@#{c}"),
      example(true, "addr", "\"\\#{c}\"@example"),
      example(i == 9 || (32..126).cover?(i), "mailbox", "\"\\#{c}\"@example")
    ]
  end
end

# Diagnostic envelope for long inputs. A CPU limit or engine error fails the run.
def stress
  [256, 512, 1024, 2048].flat_map do |n|
    [
      example(true, "addr", "a." * n + "x@y"),
      example(false, "addr", "a." * n + ".x@y"),
      example(false, "addr", "(" + " (x)" * n + "a@b"),
      example(false, "addr", '"' + "a " * n + "@b"),
      example(false, "mailbox", "word " * n + "<a@b"),
      example(false, "app", "x@" + "a-" * n),
      example(false, "addr", "a@" + "z" * (n * 16) + "\n")
    ]
  end + [example(true, "addr", "(" * 64 + ")" * 64 + "a@b"),
         example(false, "addr", "(" * 64 + ")" * 63 + "a@b")]
end

corpus = File.readlines("cases.tsv", encoding: "UTF-8")
abort "empty corpus" if corpus.empty?
rows = corpus + boundaries + stress
flipped = corpus.map do |line|
  sign, mode, input = line.chomp.split("\t")
  [sign.tr("+-", "-+"), mode, input].join("\t") + "\n"
end
corrupted = corpus.flat_map do |line|
  fields = line.chomp.split("\t")
  (3...fields.size).flat_map do |i|
    # Some bindings collapse an unset capture to an empty string.
    replacements = ['"wrong capture"']
    replacements << '""' if fields[i] == "null"
    replacements.map do |value|
      fields.dup.tap { |f| f[i] = value }.join("\t") + "\n"
    end
  end
end
abort "no capture checks" if corrupted.empty?
invalid = ["", "\n", "?\taddr\t\"a@b\"\n", "+\tother\t\"a@b\"\n", "+\taddr\n",
           "-\taddr\t123\n", "-\taddr\t\"unfinished\n", "-\taddr\t\"\\q\"\n",
           "-\taddr\t\"x\"\t\"x\"\n", "-\taddr\t\"a\"\t\"a\"\t\"b\"\tnull\n",
           "-\taddr\t\"\xff\"\n".b, "-\taddr\t\"\\udc00\"\n", "-\taddr\t\"x\"\0x\n"]
commands = {
  "Ruby #{RUBY_VERSION}" => [RbConfig.ruby, "check.rb"],
  "PCRE2" => [ARGV.fetch(0)],
  "Perl" => [ARGV.fetch(1), "check.pl"],
  "Elixir" => [ARGV.fetch(2), "--erl", "+fnu +S 2:2", "check.exs"],
  "Rust" => [ARGV.fetch(3)],
  "Zig" => [ARGV.fetch(4)],
  "Roc" => [ARGV.fetch(5)]
}
commands.each do |name, command|
  verify(command, rows, "ok")
  verify(command, flipped + corrupted, "FAIL")
  invalid.each do |bad|
    out, err, status = Open3.capture3(*command, stdin_data: bad, rlimit_cpu: [10, 12])
    unless status.exited? && !status.success? && out.empty? && !err.empty?
      abort "#{name} failed malformed row control #{bad.inspect} #{out} #{err}"
    end
  end
  puts "#{name} passed #{corpus.size} cases, #{rows.size - corpus.size} generated checks, " \
       "#{flipped.size + corrupted.size} mutations and #{invalid.size} parser controls"
end
