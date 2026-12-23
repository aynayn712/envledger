///|
fn format_contract(
  choices : String,
  required : Bool,
) -> @envledger.Contract raise {
  @envledger.parse_contract(
    "{\"version\":1,\"variables\":{\"FORMAT\":{\"type\":\"choice\",\"required\":\{required},\"choices\":[\{choices}]}}}",
  )
}

///|
test "a fleet can conflict when all two-version checks succeed" {
  let a = format_contract("\"json\",\"msgpack\"", true)
  let b = format_contract("\"msgpack\",\"cbor\"", true)
  let c = format_contract("\"cbor\",\"json\"", true)
  let observer = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"FORMAT":{"type":"text"}}}
    ),
  )
  let group = [a, b, c, observer]
  let plan = @envledger.plan_rollout_group(group[:])
  assert_eq(plan.fixture, None)
  assert_eq(plan.blockers.map(f => f.message), [
    "No value satisfies versions 1, 2, 3",
  ])
  for removed in 0..<3 {
    let remaining = [observer]
    for index in 0..<3 {
      if index != removed {
        remaining.push(group[index])
      }
    }
    let fixture = @envledger.plan_rollout_group(remaining[:]).fixture.unwrap()
    for version in remaining {
      assert_true(@envledger.audit(version, fixture).is_empty())
    }
  }
}

///|
test "a conflict explanation retains a version that requires the variable" {
  let a = format_contract("\"json\"", false)
  let b = format_contract("\"cbor\"", false)
  let c = format_contract("\"json\",\"cbor\"", true)
  let plan = @envledger.plan_rollout_group([a, b, c])
  assert_eq(plan.blockers.map(f => f.message), [
    "No value satisfies versions 1, 2, 3",
  ])
  assert_eq(@envledger.plan_rollout(a, b).fixture, Some(""))
  let missing = @envledger.parse_contract("{\"version\":1,\"variables\":{}}")
  let absent = @envledger.plan_rollout_group([a, missing, c])
  assert_eq(absent.blockers[0].code, "required_key_rejected")
  assert_eq(
    absent.blockers[0].message,
    "Version 3 requires a variable that version 2 does not declare",
  )
}

///|
test "matches direct enumeration on all 343 three-version choice combinations" {
  let alphabet = ["json", "msgpack", "cbor"]
  let catalog = []
  for mask in 1..<8 {
    let choices = []
    for index, value in alphabet {
      if (mask & (1 << index)) != 0 {
        choices.push("\"\{value}\"")
      }
    }
    catalog.push(format_contract(choices.join(","), true))
  }
  for a in catalog {
    for b in catalog {
      for c in catalog {
        let active = [a, b, c]
        let accepts_all = dotenv => {
          active
          .iter()
          .all(version => @envledger.audit(version, dotenv).is_empty())
        }
        let expected = alphabet
          .iter()
          .any(value => accepts_all("FORMAT=\{value}"))
        let plan = @envledger.plan_rollout_group(active[:])
        assert_eq(plan.blockers.is_empty(), expected)
        match plan.fixture {
          Some(fixture) => assert_true(accepts_all(fixture))
          None => assert_false(expected)
        }
      }
    }
  }
}
