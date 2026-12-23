///|
/// Diagnostics identify keys and lines without including configuration values.
#derive(Eq, Debug, ToJson)
pub(all) struct Finding {
  code : String
  key : String
  line : Int32?
  message : String
}

///|
priv struct Entry {
  value : String
  line : Int32
}

///|
fn audit_finding(
  code : String,
  key : String,
  line : Int32?,
  message : String,
) -> Finding {
  { code, key, line, message, }
}

///|
fn quoted_value(text : StringView, quote : Char) -> String? {
  let out = StringBuilder()
  let mut escaped = false
  let mut closed = false
  for ch in text[1:] {
    if closed {
      if ch == '#' {
        return Some(out.to_string())
      }
      if ch != ' ' && ch != '\t' {
        return None
      }
    } else if escaped {
      match ch {
        'n' => out.write_char('\n')
        'r' => out.write_char('\r')
        't' => out.write_char('\t')
        '"' | '\\' => out.write_char(ch)
        _ => return None
      }
      escaped = false
    } else if ch == quote {
      closed = true
    } else if ch == '\\' && quote == '"' {
      escaped = true
    } else {
      out.write_char(ch)
    }
  }
  if closed {
    Some(out.to_string())
  } else {
    None
  }
}

///|
fn read_value(raw : StringView) -> String? {
  let text = raw.trim()
  if text.has_prefix("'") {
    return quoted_value(text, '\'')
  }
  if text.has_prefix("\"") {
    return quoted_value(text, '"')
  }
  let out = StringBuilder()
  let mut space_before = true
  for ch in text {
    if ch == '#' && space_before {
      break
    }
    out.write_char(ch)
    space_before = ch == ' ' || ch == '\t'
  }
  Some(out.to_string().trim().to_owned())
}

///|
fn parse_environment(
  text : String,
  findings : Array[Finding],
) -> Map[String, Entry] {
  let entries = Map([])
  let seen = Map([])
  let content = if text.has_prefix("\u{feff}") { text[1:] } else { text[:] }
  let mut line_number = 0
  for raw in content.split("\n") {
    line_number += 1
    let line = raw.trim()
    if line.is_empty() || line.has_prefix("#") {
      continue
    }
    let assignment = if line.has_prefix("export ") ||
      line.has_prefix("export\t") {
      line[7:].trim_start()
    } else {
      line
    }
    let line = Some(line_number)
    guard assignment.split_once("=") is Some((key, raw_value)) else {
      findings.push(
        audit_finding("invalid_assignment", "", line, "Expected KEY=VALUE"),
      )
      continue
    }
    let key = key.trim().to_owned()
    if !valid_name(key) {
      findings.push(
        audit_finding(
          "invalid_key", "", line, "Invalid environment variable name",
        ),
      )
      continue
    }
    if seen.contains(key) {
      findings.push(
        audit_finding(
          "duplicate_key", key, line, "Variable was already assigned",
        ),
      )
      continue
    }
    seen[key] = ()
    guard read_value(raw_value) is Some(value) else {
      findings.push(
        audit_finding("invalid_value_syntax", key, line, "Invalid quoted value"),
      )
      continue
    }
    if value.contains("\u{0}") {
      findings.push(
        audit_finding(
          "invalid_value_syntax", key, line, "NUL is not valid in an environment variable",
        ),
      )
      continue
    }
    entries[key] = { value, line: line_number, }
  }
  entries
}

///|
fn validation_error(rule : ValueRule, value : String) -> String? {
  match rule {
    Text => if value.is_empty() { Some("Expected nonempty text") } else { None }
    Boolean =>
      if value == "true" || value == "false" {
        None
      } else {
        Some("Expected true or false")
      }
    Choice(choices) =>
      if choices.contains(value) {
        None
      } else {
        Some("Value is outside the allowed choices")
      }
    Integer(min, max) =>
      match integer(value) {
        None => Some("Expected a signed 64-bit decimal integer")
        Some(n) if min is Some(low) && n < low =>
          Some("Integer is below the minimum")
        Some(n) if max is Some(high) && n > high =>
          Some("Integer is above the maximum")
        Some(_) => None
      }
  }
}

///|
/// Check a dotenv document. Syntax findings precede semantic findings, which are ordered by key.
pub fn audit(contract : Contract, dotenv : String) -> Array[Finding] {
  let findings = []
  let entries = parse_environment(dotenv, findings)
  let names = contract.rules.keys().collect()
  names.sort_by(String::lexical_compare)
  for key in names {
    let rule = contract.rules[key]
    match entries.get(key) {
      None if rule.required =>
        findings.push(
          audit_finding(
            "missing_required",
            key,
            None,
            "Required variable is missing",
          ),
        )
      Some(entry) =>
        if validation_error(rule.value, entry.value) is Some(message) {
          findings.push(
            audit_finding("invalid_value", key, Some(entry.line), message),
          )
        }
      _ => ()
    }
  }
  let unknown = entries
    .keys()
    .filter(key => !contract.rules.contains(key))
    .collect()
  unknown.sort_by(String::lexical_compare)
  for key in unknown {
    findings.push(
      audit_finding(
        "unknown_key",
        key,
        Some(entries[key].line),
        "Variable is outside the contract",
      ),
    )
  }
  findings
}
