# RFC 5322 email regex

Revive the [original Ruby gist](https://gist.github.com/pmarreck/4626713)
as one readable, reusable regular expression and an executable, language-neutral
specification. Use the MIT License for this project and preserve the original
gist and its history.

## Goals

- Keep one canonical regex definition outside host-language string literals.
  Every harness must load it. No second implementation of the grammar in a
  wrapper. Keep syntax adapters mechanical and document any differences.
- Make a whole-input decision. A substring, a good line among bad lines and
  otherwise valid input followed by an unmatched newline cannot pass.
  Preserve legitimate RFC folding and nested comments.
- Test every criticism and example in the gist discussion, including disabled
  tests, capture behavior and the linked Gravaty report. Look for additional
  published failures and test corpora. Record provenance, licensing and the
  reasoning behind disputed cases. Judge against the relevant RFC production.
- Distinguish bare addr-spec syntax from display-name mailboxes and stricter
  application rules. When a reported expectation conflicts with the RFC,
  retain the example and show both expectations with an explanation. Avoid
  claims about DNS, delivery or mailbox ownership.
- Give each short language harness, including Ruby, the same symbolic test
  data. Each independently parses the examples and builds native assertions
  at runtime. Preserve spaces, CRLF, backslashes, quotes, Unicode and empty
  strings exactly. No language-specific copies of cases or expected results.
- Demonstrate portability using real distinct engines. Named captures,
  subroutine calls and recursion are separate capabilities. Document the
  tested versions, flags, limitations and capture guarantees.

## Evidence

A single Nix-backed test command exercises all supported harnesses against
the same inputs. Show each consumed the entire corpus, fails on malformed
fixtures or a reversed expectation and detects known regressions. Include
examples of use and a short compatibility table. Keep harnesses easy to port.
