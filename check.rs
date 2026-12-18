#![forbid(unsafe_code)]

use pcre2::bytes::{Regex, RegexBuilder};
use std::{collections::HashMap, error::Error, fs, io, process::ExitCode};

type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn patterns(source: &str) -> Result<HashMap<&'static str, Regex>> {
    let mut patterns = HashMap::new();
    let mut builder = RegexBuilder::new();
    builder.extended(true).utf(true);
    patterns.insert("addr", builder.build(source)?);
    for profile in ["mailbox", "legacy", "app"] {
        let switch = format!("(?<{profile}>)");
        let marker = format!("{switch}{{0}}");
        let (before, after) = source.split_once(&marker).ok_or("missing profile")?;
        let selected = format!("{before}{switch}{{1}}{after}");
        patterns.insert(profile, builder.build(&selected)?);
    }
    Ok(patterns)
}

fn string(field: &str) -> Result<String> {
    if !field.starts_with('"') || !field.ends_with('"') {
        return Err("expected a JSON string".into());
    }
    Ok(serde_json::from_str(field)?)
}

fn check(line: &str, patterns: &HashMap<&str, Regex>) -> Result<bool> {
    let fields: Vec<_> = line.split('\t').collect();
    let [sign, profile, input, rest @ ..] = fields.as_slice() else {
        return Err("missing fields".into());
    };
    let re = patterns.get(profile).ok_or("unknown profile")?;
    let input = string(input)?;
    let expected = match (*sign, rest) {
        ("-", []) => return Ok(!re.is_match(input.as_bytes())?),
        ("+", []) => return Ok(re.is_match(input.as_bytes())?),
        ("+", [local, domain, display]) => {
            let local = string(local)?;
            let domain = string(domain)?;
            let name = if *display == "null" {
                None
            } else {
                Some(string(display)?)
            };
            [
                ("addr_spec", Some(format!("{local}@{domain}"))),
                ("local_part", Some(local)),
                ("domain", Some(domain)),
                ("display_name", name),
            ]
        }
        _ => return Err("invalid sign or captures".into()),
    };
    let Some(captures) = re.captures(input.as_bytes())? else {
        return Ok(false);
    };
    Ok(expected.iter().all(|(name, value)| {
        captures.name(name).map(|m| m.as_bytes()) == value.as_deref().map(str::as_bytes)
    }))
}

fn main() -> Result<ExitCode> {
    let patterns = patterns(&fs::read_to_string("email.regex")?)?;
    let mut rows = 0;
    let mut failed = false;
    for line in io::stdin().lines() {
        rows += 1;
        let ok = check(&line?, &patterns).map_err(|err| format!("row {rows}: {err}"))?;
        println!("{} {rows}", if ok { "ok" } else { "FAIL" });
        failed |= !ok;
    }
    if rows == 0 {
        return Err("empty corpus".into());
    }
    Ok(ExitCode::from(u8::from(failed)))
}
