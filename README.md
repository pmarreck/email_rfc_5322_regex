# RFC 5322 email regex

[**email.regex**](email.regex) matches a whole ASCII address. The default
accepts the obsolete syntax a mail reader can encounter. Select a profile
when you need a display name or a narrower input policy.

## Ruby

```ruby
require_relative "ruby_email_rfc_5322_regexp"

email = RFC5322.pattern
email.match?("a..b@example.org") # false
email.match?("a@b\n")           # false
email.match?("a@b (work)")      # true

mailbox = RFC5322.pattern(:mailbox)
m = mailbox.match('"Firstname Lastname" <first@example.org>')
m[:display_name] # => '"Firstname Lastname"'
m[:addr_spec]    # => "first@example.org"
m[:local_part]   # => "first"
m[:domain]       # => "example.org"
```

The Ruby module reads `email.regex` on load. Each profile compiles once on
first use and returns the same frozen `Regexp` on subsequent calls.
The Ruby API accepts only `:addr` (the default), `:mailbox`, `:legacy`
and `:app`. String names and unknown symbols raise `ArgumentError`.

After editing the file in a running Ruby session, call `RFC5322.reload!`
to reread it and clear the cache. Fetch the profiles you need again.
Existing references keep their previous behavior.

```ruby
RFC5322.reload!
email = RFC5322.pattern
```

## Elixir

Run this in IEx from the project directory. [RFC5322](rfc5322.ex) reads
`email.regex` when the module compiles. Call `compile!/0` once at runtime
and reuse the map of regexes keyed by `:addr`, `:mailbox`, `:legacy` and `:app`.

```elixir
Code.require_file("rfc5322.ex")
patterns = RFC5322.compile!()

true = Regex.match?(patterns.addr, "first@example.org")
false = Regex.match?(patterns.addr, "a..b@example.org")

%{"display_name" => "Joe Smith", "addr_spec" => "joe@example.org"} =
  Regex.named_captures(patterns.mailbox, "Joe Smith <joe@example.org>")
```

For an absent display name, `Regex.named_captures/2` returns `""`.
The [Elixir harness](check.exs) uses `:re.run/3` with capture offsets to
distinguish an unset group from an empty match and report engine errors.

## Choosing a profile

| Profile | Accepts | Example |
| --- | --- | --- |
| `addr` | One addr-spec, including obsolete words, controls and folds | `a."b c"@example.org` |
| `mailbox` | Modern bare or angle address with optional display name | `"Joe Q. Public" <joe@example.org>` |
| `legacy` | Mailbox with obsolete forms including routes and periods in display names | `Joe Q. Public <joe@example.org>` |
| `app` | A single-line dot-atom or quoted local part and a restricted host | `"a b"@example.org` |

The application profile excludes surrounding whitespace and comments.
Host labels allow ASCII letters, digits and interior hyphens. All-numeric
hosts must be four decimal octets from 0 through 255 without leading zeros.
IPv4 may also appear in brackets. Single labels are allowed. This policy
models the gist examples. It omits IPv6, DNS length checks and TLD rules.

The mail profiles follow the [RFC 5322 grammar](https://www.rfc-editor.org/rfc/rfc5322#section-3.4)
and [verified corrections](https://www.rfc-editor.org/rfc/inline-errata/rfc5322.html).
A domain literal can hold text that isn't an IP address. A comment can
follow a domain. A fold requires CRLF and following space or tab. Obsolete
quoted pairs can contain escaped CR, LF and NUL. Never insert untrusted
matches into a header without separate checks for safe message generation.
Groups, lists, field names, wire line lengths, internationalized email,
SMTP rules, DNS and deliverability are outside the grammar.

See [regression notes](SOURCES.md) for the nine gist comments, the four
disabled examples, Gravaty, isemail, and why a literal containing `#$@`
can change when pasted into Ruby.

## Porting the pattern

Read the file as text and compile in extended mode. For a nondefault profile,
change just its empty group on the switch line from zero repetitions to one,
for example `(?<mailbox>){0}` to `(?<mailbox>){1}`. Select at most one.
Keep the absolute anchors and case-sensitive matching.

| Tested on Linux amd64 | Options and adaptation | Harness |
| --- | --- | --- |
| Ruby 3.4.9, Onigmo | `Regexp::EXTENDED`, UTF-8 input | [Ruby](check.rb) |
| [PCRE2 10.50](https://github.com/pmarreck/pcre2/tree/9e289ee484482a286460f2691b2d4d5cca00df46), 8-bit | `PCRE2_EXTENDED \| PCRE2_UTF`, explicit lengths, ordinary `pcre2_match` | [C](check.c) |
| Perl 5.42.3 | `/x`, translate each `\g<name>` call to `(?&name)` | [Perl](check.pl) |
| Elixir 1.18.5, Erlang/OTP 28, PCRE2 10.47 | `Regex.compile!/2` with `"xu"`, no syntax changes | [Elixir](check.exs) |
| Rust 1.98.1, PCRE2 10.50 | `RegexBuilder` with extended and UTF modes | [Rust](check.rs) |
| Zig 0.16.0, PCRE2 10.50 | C header import, explicit byte lengths, extended and UTF modes | [Zig](check.zig) |
| Roc 0.1.0, PCRE2 10.50 | Native [C host](roc-host.c), explicit byte lengths, extended and UTF modes | [Roc](check.roc) |

The four captures in the Ruby example are raw substrings. Local part and
domain include any surrounding comments and folds. Display name retains
quotes, escapes and internal spacing, excludes surrounding comments and
whitespace, and is unset when absent. The address excludes angle brackets
and any route. Other groups are implementation details. PCRE2 restores
captures on subroutine return, so public captures sit outside calls. Perl
can optimize away individually skipped definitions. One skipped block
holds the callable definitions for all engines. Ports require subroutine
calls, recursion, conditionals and possessive quantifiers in addition to
named captures.

## Running the specification

Run `./test` with Nix and flakes enabled. It builds the pinned dependencies
and runs every harness afresh. `./build` prints the package path. The
package contains `share/email-regex` and an independent `bin/check-email`
runner. Ruby, Perl and Elixir use their standard JSON libraries. C uses Jansson
because neither C nor PCRE2 supplies a length-aware JSON decoder.
Rust uses `serde_json` for JSON strings and the safe `pcre2` binding for
recursive patterns. Nix checks that the binding selects the same pinned
library as C. Zig imports the same PCRE2 header directly and uses
`std.json`. Roc parses each row, selects the profile and checks the verdict
and captures. Its [platform](main.roc) provides file I/O, Jansson string
decoding and PCRE2 matching. Nix generates the C interface from the Roc
declarations using the glue specification from the pinned compiler release.
Rust, Zig and Roc each compile the four profiles once per process.

To run one of these checks on the shared rows from the project root,
use its Nix target. Each prints a verdict and row number for every example.

```sh
nix run .#check-zig < cases.tsv
nix run .#check-rust < cases.tsv
nix run .#check-roc < cases.tsv
```

[**cases.tsv**](cases.tsv) is UTF-8 with one example per line. Separate
fields with literal tabs. Use `+` for a match and `-` for rejection, then
the profile and a JSON string. A positive row can add three fields for
the exact local part, domain and display name. Only the last can be
`null`. The harnesses also check the resulting addr-spec.

```text
-	addr	"a@b\n"
+	mailbox	"Name <a@b>"	"a"	"b"	"Name"
+	addr	"a@b"	"a"	"b"	null
```

Each harness parses the same rows, makes its own assertions and reports
each row number. The suite checks the ordered results, reverses every
verdict, corrupts each expected capture separately and supplies malformed
records. It also sweeps all 128 ASCII characters in four contexts and
tests valid and broken subjects up to 32 KiB of domain text and 64 nested
comments. A 10 CPU-second soft limit per harness process guards the suite.
An engine error or resource limit fails the run. These finite tests give
no universal runtime or depth guarantee. Bound input and matching resources
for your deployment.

## License

This project uses the [MIT License](LICENSE). The
[original Ruby gist](https://gist.github.com/pmarreck/4626713) retains
its BSD 3-Clause notice.
