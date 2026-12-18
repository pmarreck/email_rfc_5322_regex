app [check!, setup!] { pf: platform "roc/main.roc" }

import pf.Host

profiles : List(Str)
profiles = ["addr", "mailbox", "legacy", "app"]

slot : Str -> Try(U8, [Unknown])
slot = |profile| {
	var $index = 0.U8
	for name in profiles {
		if name == profile {
			return Ok($index)
		}
		$index = $index + 1
	}
	Err(Unknown)
}

variant : Str, Str -> Try(Str, [MissingSwitch])
variant = |source, profile| {
	if profile == "addr" {
		return Ok(source)
	}
	match source.split_on("(?<${profile}>){0}") {
		[before, after] => Ok("${before}(?<${profile}>){1}${after}")
		_ => Err(MissingSwitch)
	}
}

setup! : List(U8) => Bool
setup! = |bytes| {
	source = match Str.from_utf8(bytes) {
		Ok(text) => text
		Err(_) => return False
	}
	for profile in profiles {
		match (slot(profile), variant(source, profile)) {
			(Ok(index), Ok(pattern)) => Host.compile!(index, pattern.to_utf8())
			_ => return False
		}
	}
	True
}

Expectation : [Accept, Reject, Captures(Str, Str, Str)]

Row : { index : U8, subject : Str, expected : Expectation }

parse : Str -> Try(Row, [Invalid, Unknown])
parse = |line| {
	(profile, subject, expected) = match line.split_on("\t") {
		["+", mode, input] => (mode, input, Accept)
		["-", mode, input] => (mode, input, Reject)
		["+", mode, input, local, domain, display] => (mode, input, Captures(local, domain, display))
		_ => return Err(Invalid)
	}
	Ok({ index: slot(profile)?, subject, expected })
}

check! : List(U8) => U8
check! = |bytes| {
	line = match Str.from_utf8(bytes) {
		Ok(text) => text
		Err(_) => return 2
	}
	row = match parse(line) {
		Ok(value) => value
		Err(_) => return 2
	}
	subject = Host.decode!(row.subject.to_utf8())
	actual = Host.run!(row.index, subject)
	passed = match row.expected {
		Accept => actual.matched
		Reject => !actual.matched
		Captures(local, domain, display) => {
			left = Host.decode!(local.to_utf8())
			right = Host.decode!(domain.to_utf8())
			named = display != "null"
			name = if (named) Host.decode!(display.to_utf8()) else []
			actual == {
				matched: True,
				named,
				display: name,
				local: left,
				domain: right,
				address: left.append(64).concat(right),
			}
		}
	}
	if (passed) 0 else 1
}

expect variant("(?<app>){0}", "app") == Ok("(?<app>){1}")
expect variant("(?<app>){0}(?<app>){0}", "app") == Err(MissingSwitch)
expect parse("-\taddr\t\"\"") == Ok({ index: 0, subject: "\"\"", expected: Reject })
expect parse("+\tbogus\t\"\"") == Err(Unknown)
expect parse("-\taddr\t\"\"\t\"\"\t\"\"\tnull") == Err(Invalid)
