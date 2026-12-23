///|
fn change(code : String, key : String, message : String) -> Finding {
  { code, key, line: None, message, }
}

///|
/// Report contract changes that may reject a previously valid dotenv file.
/// Treat changes between different rule types conservatively.
pub fn breaking_changes(before : Contract, after : Contract) -> Array[Finding] {
  let findings = []
  let names = before.rules.keys().collect()
  for key, _ in after.rules {
    if !before.rules.contains(key) {
      names.push(key)
    }
  }
  names.sort_by(String::lexical_compare)
  for key in names {
    match (before.rules.get(key), after.rules.get(key)) {
      (Some(_), None) =>
        findings.push(
          change("removed_key", key, "Previously accepted variable was removed"),
        )
      (None, Some(rule)) if rule.required =>
        findings.push(change("new_required", key, "New variable is required"))
      (Some(old), Some(next)) => {
        if !old.required && next.required {
          findings.push(
            change("now_required", key, "Optional variable became required"),
          )
        }
        match (old.value, next.value) {
          (Text, Text) | (Boolean, Boolean) => ()
          (Integer(old_min, old_max), Integer(new_min, new_max)) => {
            let narrows_min = match (old_min, new_min) {
              (Some(a), Some(b)) => b > a
              (None, Some(b)) => b > -9223372036854775808L
              _ => false
            }
            let narrows_max = match (old_max, new_max) {
              (Some(a), Some(b)) => b < a
              (None, Some(b)) => b < 9223372036854775807L
              _ => false
            }
            if narrows_min || narrows_max {
              findings.push(
                change("narrowed_range", key, "Integer range was narrowed"),
              )
            }
          }
          (Choice(old_choices), Choice(new_choices)) =>
            if old_choices.iter().any(value => !new_choices.contains(value)) {
              findings.push(
                change("removed_choice", key, "An allowed choice was removed"),
              )
            }
          _ =>
            findings.push(
              change("changed_type", key, "Value rule type changed"),
            )
        }
      }
      _ => ()
    }
  }
  findings
}
