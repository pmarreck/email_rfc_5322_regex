require "open3"
require "rbconfig"

rows = File.readlines("cases.tsv")
expected = rows.each_index.map { |i| "ok #{i + 1}\n" }.join
{ "Ruby #{RUBY_VERSION}" => [RbConfig.ruby, "check.rb"], "PCRE2" => [ARGV.fetch(0)] }.each do |name, command|
  out, err, status = Open3.capture3(*command, stdin_data: rows.join)
  abort "#{name} #{status}\n#{err}#{out.lines.grep_v(/^ok /).join}" unless status.success? && out == expected && err.empty?
  puts "#{name} passed #{rows.size} cases"
end
