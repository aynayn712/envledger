///|
/// If there are no blockers, the fixture satisfies every supplied version.
pub(all) struct RolloutPlan {
  blockers : Array[Finding]
  fixture : String?
}

///|
priv struct VersionRule {
  version : Int32
  rule : Rule
}

///|
fn common_value(rules : Array[VersionRule]) -> String? {
  let mut low = -9223372036854775808L
  let mut high = 9223372036854775807L
  let mut needs_integer = false
  let mut needs_boolean = false
  let mut candidates : Array[String]? = None
  for item in rules {
    match item.rule.value {
      Choice(values) => if candidates is None { candidates = Some(values) }
      Boolean => needs_boolean = true
      Integer(min, max) => {
        needs_integer = true
        if min is Some(n) {
          low = Int64::max(low, n)
        }
        if max is Some(n) {
          high = Int64::min(high, n)
        }
      }
      Text => ()
    }
  }
  if candidates is None && needs_boolean {
    candidates = Some(["false", "true"])
  }
  if candidates is Some(values) {
    return values
      .iter()
      .find_first(value => {
        rules
        .iter()
        .all(item => validation_error(item.rule.value, value) is None)
      })
  }
  if !needs_integer {
    return Some("example")
  }
  if low > high {
    return None
  }
  let n = if low <= 0L && 0L <= high { 0L } else { low }
  Some(n.to_string())
}

///|
/// Delete a version only when the remaining set still forces an impossible value.
/// Adding restrictions cannot make an impossible subset satisfiable, so one pass
/// produces a conflict that would disappear if any returned version were omitted.
fn conflict_versions(rules : Array[VersionRule]) -> String {
  let core = rules.copy()
  let mut index = 0
  while index < core.length() {
    let skip = core[index].version
    let candidate = core.iter().filter(item => item.version != skip).collect()
    if candidate.iter().any(item => item.rule.required) &&
      common_value(candidate) is None {
      ignore(core.remove(index))
    } else {
      index += 1
    }
  }
  core.map(item => item.version.to_string()).join(", ")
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
  plan_rollout_group([before, after])
}

///|
/// Find a fixture shared by all supplied contracts. Version numbers in blocker
/// messages are one-based input positions. Each conflicting set is irreducible
/// for that variable. A group with no contracts has an empty valid fixture.
pub fn plan_rollout_group(contracts : ArrayView[Contract]) -> RolloutPlan {
  let required = Map([])
  for index, contract in contracts {
    for key, rule in contract.rules {
      if rule.required && !required.contains(key) {
        required[key] = index + 1
      }
    }
  }
  let keys = required.keys().collect()
  keys.sort_by(String::lexical_compare)
  let out = StringBuilder()
  let blockers = []
  for key in keys {
    let rules = []
    let mut rejected = None
    for index, contract in contracts {
      let version = index + 1
      if contract.rules.get(key) is Some(rule) {
        rules.push({ version, rule, })
      } else {
        rejected = Some(version)
        break
      }
    }
    let (code, message) = match rejected {
      Some(1) if contracts.length() == 2 =>
        (
          "required_by_new_only", "New version requires a variable rejected by the old contract",
        )
      Some(2) if contracts.length() == 2 =>
        (
          "required_by_old_only", "Old version requires a variable rejected by the new contract",
        )
      Some(version) => {
        let requiring = required[key]
        (
          "required_key_rejected",
          "Version \{requiring} requires a variable that version \{version} does not declare",
        )
      }
      None =>
        match common_value(rules) {
          Some(value) => {
            write_assignment(out, key, value)
            continue
          }
          None if contracts.length() == 2 =>
            ("disjoint_rules", "No value satisfies both contracts")
          None =>
            (
              "disjoint_rules",
              "No value satisfies versions \{conflict_versions(rules)}",
            )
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
