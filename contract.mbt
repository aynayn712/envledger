///|
priv enum ValueRule {
  Text
  Boolean
  Integer(Int64?, Int64?)
  Choice(Array[String])
}

///|
priv struct Rule {
  required : Bool
  value : ValueRule
}

///|
/// A version 1 environment contract. Use `parse_contract` to construct one.
pub struct Contract {
  priv rules : Map[String, Rule]
}

///|
#derive(Debug)
pub suberror ContractError {
  InvalidContract(String)
}

///|
fn name_start(ch : Char) -> Bool {
  ('A' <= ch && ch <= 'Z') || ('a' <= ch && ch <= 'z') || ch == '_'
}

///|
fn valid_name(name : String) -> Bool {
  if name.is_empty() {
    return false
  }
  let mut first = true
  for ch in name {
    if !name_start(ch) && !(!first && '0' <= ch && ch <= '9') {
      return false
    }
    first = false
  }
  true
}

///|
fn integer(text : String) -> Int64? {
  let digits = if text.has_prefix("-") || text.has_prefix("+") {
    text[1:]
  } else {
    text[:]
  }
  if digits.is_empty() {
    return None
  }
  for ch in digits {
    if ch < '0' || ch > '9' {
      return None
    }
  }
  Some(@string.parse_int64(text)) catch {
    _ => None
  }
}

///|
fn read_bound(
  fields : Map[String, Json],
  name : String,
  key : String,
) -> Int64? raise ContractError {
  match fields.get(key) {
    None => None
    Some(String(text)) =>
      match integer(text) {
        Some(n) => Some(n)
        None =>
          raise InvalidContract(
            "\{name}: \{key} must be a signed 64-bit decimal string",
          )
      }
    _ =>
      raise InvalidContract(
        "\{name}: \{key} must be a signed 64-bit decimal string",
      )
  }
}

///|
fn read_rule(name : String, node : Json) -> Rule raise ContractError {
  guard node is Object(fields) else {
    raise InvalidContract("\{name}: rule must be an object")
  }
  let required = match fields.get("required") {
    None => false
    Some(True) => true
    Some(False) => false
    _ => raise InvalidContract("\{name}: required must be boolean")
  }
  let value = match fields.get("type") {
    Some(String("text")) => Text
    Some(String("boolean")) => Boolean
    Some(String("integer")) => {
      let min = read_bound(fields, name, "min")
      let max = read_bound(fields, name, "max")
      if min is Some(low) && max is Some(high) && low > high {
        raise InvalidContract("\{name}: min exceeds max")
      }
      Integer(min, max)
    }
    Some(String("choice")) => {
      guard fields.get("choices") is Some(Array(options)) && !options.is_empty() else {
        raise InvalidContract(
          "\{name}: choices must be a nonempty array of strings",
        )
      }
      let choices = []
      for option in options {
        guard option is String(text) &&
          !text.contains("\u{0}") &&
          !choices.contains(text) else {
          raise InvalidContract(
            "\{name}: choices must contain distinct strings without NUL",
          )
        }
        choices.push(text)
      }
      Choice(choices)
    }
    _ =>
      raise InvalidContract(
        "\{name}: expected type text, boolean, integer, or choice",
      )
  }
  for key, _ in fields {
    if key == "required" || key == "type" {
      continue
    }
    match value {
      Integer(_, _) if key == "min" || key == "max" => ()
      Choice(_) if key == "choices" => ()
      _ => raise InvalidContract("\{name}: unexpected rule field")
    }
  }
  { required, value, }
}

///|
pub fn parse_contract(text : String) -> Contract raise ContractError {
  let root = @json.parse(text, reject_duplicate_keys=true) catch {
    _ => raise InvalidContract("Invalid JSON contract")
  }
  guard root is Object(fields) &&
    fields.length() == 2 &&
    fields.get("version") is Some(Number(1.0, ..)) &&
    fields.get("variables") is Some(Object(variables)) else {
    raise InvalidContract("Expected a version 1 object with variables")
  }
  let rules = Map([])
  for name, node in variables {
    if !valid_name(name) {
      raise InvalidContract("Invalid environment variable name in contract")
    }
    rules[name] = read_rule(name, node)
  }
  { rules, }
}
