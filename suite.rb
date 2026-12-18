require "open3"
require "rbconfig"
require "json"
require "tmpdir"
require "fileutils"

# Exercise the real loader against a private copy so the checkout stays untouched.
def verify_ruby_cache
  Dir.mktmpdir do |dir|
    loader = "ruby_email_rfc_5322_regexp.rb"
    FileUtils.cp(loader, dir)
    path = File.join(dir, "email.regex")
    source = File.binread("email.regex")
    File.binwrite(path, source)
    require File.join(dir, loader)

    profiles = %w[addr mailbox legacy app]
    original = profiles.to_h { |name| [name, RFC5322.pattern(name)] }
    raise "default cache miss" unless RFC5322.pattern.equal?(original["addr"])
    raise "unexpected global EMAIL" if Object.const_defined?(:EMAIL, false)
    File.binwrite(path, "(?!)\n" + source)
    original.each do |name, re|
      raise "expected frozen Regexp for #{name}" unless re.is_a?(Regexp) && re.frozen?
      raise "cache miss for #{name}" unless re.equal?(RFC5322.pattern(name)) && re.match?("a@b")
    end

    RFC5322.reload!
    File.binwrite(path, source)
    raise "reload changed a caller's reference" unless original["addr"].match?("a@b")
    profiles.each do |name|
      re = RFC5322.pattern(name)
      raise "stale #{name}" if re.match?("a@b")
      raise "uncached #{name}" unless re.equal?(RFC5322.pattern(name))
    end

    # Invalid syntax should surface on first lookup, never during reload.
    File.binwrite(path, "(\n" + source)
    RFC5322.reload!
    begin
      RFC5322.pattern
      raise "accepted broken regex"
    rescue RegexpError
      # Expected.
    end
    File.binwrite(path, source)
    RFC5322.reload!
    raise "failed to recover" unless RFC5322.pattern.match?("a@b")
  end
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
  (3...fields.size).map do |i|
    fields.dup.tap { |f| f[i] = '"wrong capture"' }.join("\t") + "\n"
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
  "Perl" => [ARGV.fetch(1), "check.pl"]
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
