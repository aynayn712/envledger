///|
/// If there are no blockers, the fixture satisfies both versions of the contract.
pub(all) struct RolloutPlan {
  blockers : Array[Finding]
  fixture : String?
}

///|
fn common_value(a : ValueRule, b : ValueRule) -> String? {
  match (a, b) {
    (Choice(options), other) | (other, Choice(options)) =>
      options.iter().find_first(value => validation_error(other, value) is None)
    (Integer(lo1, hi1), Integer(lo2, hi2)) => {
      let low = Int64::max(
        lo1.unwrap_or(-9223372036854775808L),
        lo2.unwrap_or(-9223372036854775808L),
      )
      let high = Int64::min(
        hi1.unwrap_or(9223372036854775807L),
        hi2.unwrap_or(9223372036854775807L),
      )
      if low > high {
        None
      } else {
        let n = if low <= 0L && 0L <= high { 0L } else { low }
        Some(n.to_string())
      }
    }
    (Text, Integer(lo, hi)) | (Integer(lo, hi), Text) =>
      common_value(Integer(lo, hi), Integer(lo, hi))
    (Boolean, Integer(_, _)) | (Integer(_, _), Boolean) => None
    (Boolean, _) | (_, Boolean) => Some("false")
    (Text, Text) => Some("example")
  }
}

///|
fn write_assignment(out : StringBuilder, key : String, value : String) -> Unit {
  out.write_string(key)
  out.write_string("=\"")
  for ch in value {
    match ch {
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_string("\\t")
      '"' => out.write_string("\\\"")
      '\\' => out.write_string("\\\\")
      _ => out.write_char(ch)
    }
  }
  out.write_string("\"\n")
}

///|
/// Find a shared dotenv fixture for old and new versions during a rolling deployment.
/// Under the strict key policy, a required key must be declared by both versions.
/// Optional keys can be omitted, so only the union of required keys needs a value.
/// The generated fixture contains synthetic values derived from the contracts.
pub fn plan_rollout(before : Contract, after : Contract) -> RolloutPlan {
  let required = before.rules
    .iter()
    .filter_map(pair => {
      let (key, rule) = pair
      if rule.required {
        Some(key)
      } else {
        None
      }
    })
    .collect()
  for key, rule in after.rules {
    if rule.required && !(before.rules.get(key) is Some(old) && old.required) {
      required.push(key)
    }
  }
  required.sort_by(String::lexical_compare)
  let out = StringBuilder()
  let blockers = []
  for key in required {
    let (code, message) = match (before.rules.get(key), after.rules.get(key)) {
      (None, _) =>
        (
          "required_by_new_only", "New version requires a variable rejected by the old contract",
        )
      (_, None) =>
        (
          "required_by_old_only", "Old version requires a variable rejected by the new contract",
        )
      (Some(old), Some(next)) =>
        match common_value(old.value, next.value) {
          Some(value) => {
            write_assignment(out, key, value)
            continue
          }
          None => ("disjoint_rules", "No value satisfies both contracts")
        }
    }
    blockers.push({ code, key, line: None, message, })
  }
  {
    blockers,
    fixture: if blockers.is_empty() {
      Some(out.to_string())
    } else {
      None
    },
  }
}
