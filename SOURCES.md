# Regression notes

These notes cover the first nine comments in the
[original discussion](https://gist.github.com/pmarreck/4626713#comments).
The numbers below are gist comment IDs. The tests use the reported inputs
and are independent of the posted test code.

| IDs | Observation and decision |
| --- | --- |
| 896033 | A quoted display name belongs to a mailbox. Capture the whole display name, quotes included, separately from the address. |
| 2150833 | An at sign alone fails even in the old expression. A matching substring anywhere was enough to pass. Exercise both cases. |
| 2233767, 2274217 | Line anchors allow unrelated lines. Even Ruby's \Z allows a final LF. Use \A and \z and permit folds only inside the grammar. |
| 2337653, 4024963 | Run both signs of the linked MSDN-style examples, including the four disabled cases. Test both the actual “Joe” argument and the complete Smith mailbox suggested by the label. |
| 3005099, 3619879 | [Gravaty bug 39928](https://savannah.nongnu.org/bugs/?39928) concerns a mailbox. See below. |
| 4024964 | Passing these examples cannot establish complete email validation. State the supported productions and limits. |

## Before the fix

Running the original file at 63f655d with Ruby 3.4.13 and inspecting
`EMAIL.match(input)&.to_s` gave these results (JSON spelling).

| Input | Match |
| --- | --- |
| `"a..b@example.org"` | `"b@example.org"` |
| `"x@a@b"` | `"x@a"` |
| `"a@b\n"` | `"a@b"` |
| `"\"Firstname Lastname\" <firstname@lastname.com>"` | `"firstname@lastname.com"` with no quoted_string capture |
| `"Joe Q. Public <john.q.public@example.com>"` | `"john.q.public@example.com"` |
| `"a.b(c).d@e"` | `"d@e"` |

In the last case the atomic dot-atom committed too early. Adding anchors
alone would wrongly reject this obsolete local part.

## Disputed examples

* The literal garbage input `#@%^%#$@#$@#.com` contains three at signs.
  Ruby interprets each `#$@` inside double quotes as interpolation of the
  exception backtrace. Outside a rescue the result is `#@%^%#.com`, a
  syntactically valid addr-spec. Its domain fails the application policy.
* A trailing comment is CFWS. A leading hyphen and numeric labels are legal
  in a dot-atom domain. The application examples assume a narrower domain
  policy including IPv4 octet bounds. [SMTP](https://www.rfc-editor.org/rfc/rfc5321#section-4.1.2)
  has separate rules and uses brackets for address literals.
* [RFC 5322 Appendix A.1.2](https://www.rfc-editor.org/rfc/rfc5322#appendix-A.1.2)
  quotes Joe Q. Public because a period is special in a modern phrase.
  Section 4.1 allows it in obs-phrase. Appendix A.6.1 uses that very
  spelling alongside an obsolete route and a spaced domain. Neither spelling with angle brackets
  is a bare addr-spec. Groups in A.1.3 and A.5 are outside a single mailbox.
* The [linked Mercurial test](https://hg.savannah.nongnu.org/hgweb/gravaty/file/29f7ab331849/test/gravaty/utils/test_rfc5322.rb)
  also has a counterpart in [Gravaty 10.0.0](https://rubygems.org/gems/gravaty/versions/10.0.0)
  under test/gravaty/utils/test_rfc5322.rb. I inspected the released file
  as text. Its GPL-3.0-or-later code is excluded, and identity with that
  historical revision is unconfirmed. The cases here draw on the report
  and RFC examples. Ruby nil has no wire representation.
* The [verified errata](https://www.rfc-editor.org/rfc/inline-errata/rfc5322.html)
  include 1908 (obsolete folds may start with CRLF), 2515 and 2579
  (revised A.5 examples avoid comments beside @). Section 3.4.1 discourages
  those comments but allows them. Test both versions. [Erratum 3135](https://www.rfc-editor.org/errata/eid3135)
  is held for document update. Keep the published empty quoted string.
* [Dominic Sayers' isemail tests](https://github.com/dominicsayers/isemail/blob/master/test/tests.xml)
  (3.05, BSD-3-Clause project) suggested independent cases for quoted
  backslashes (48), ASCII IDN labels (100), DEL in comments (126), folds
  (144), malformed IPv6 inside a syntactic literal (159), escaped non-ASCII
  (160) and comments after dots (165). No XML or code is vendored.
  DNS-based outcomes don't decide grammar membership.
