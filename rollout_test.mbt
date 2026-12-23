///|
test "finds common assignments and quotes synthetic values without losing data" {
  let before = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"PORT":{"type":"integer","min":"1000","max":"6000","required":true},"MODE":{"type":"choice","choices":["legacy","quoted \"line\"\nnext"],"required":true},"ONLY_OLD":{"type":"boolean"}}}
    ),
  )
  let after = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"PORT":{"type":"integer","min":"5000","max":"9000","required":true},"MODE":{"type":"choice","choices":["prod","quoted \"line\"\nnext"],"required":true},"ONLY_NEW":{"type":"boolean"}}}
    ),
  )
  let plan = @envledger.plan_rollout(before, after)
  assert_true(plan.blockers.is_empty())
  let fixture = plan.fixture.unwrap()
  assert_eq(fixture, "MODE=\"quoted \\\"line\\\"\\nnext\"\nPORT=\"5000\"\n")
  assert_true(@envledger.audit(before, fixture).is_empty())
  assert_true(@envledger.audit(after, fixture).is_empty())
  assert_false(@envledger.breaking_changes(before, after).is_empty())
}

///|
test "reports every impossible requirement and suppresses incomplete fixtures" {
  let before = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"OLD":{"type":"text","required":true},"PORT":{"type":"integer","max":"1000","required":true},"TYPE":{"type":"boolean","required":true},"STATE":{"type":"choice","choices":[""]}}}
    ),
  )
  let after = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"NEW":{"type":"text","required":true},"PORT":{"type":"integer","min":"1001","required":true},"TYPE":{"type":"integer","required":true},"STATE":{"type":"text","required":true}}}
    ),
  )
  let plan = @envledger.plan_rollout(before, after)
  assert_eq(plan.fixture, None)
  assert_eq(plan.blockers.map(f => f.key), [
    "NEW", "OLD", "PORT", "STATE", "TYPE",
  ])
  assert_eq(plan.blockers.map(f => f.code), [
    "required_by_new_only", "required_by_old_only", "disjoint_rules", "disjoint_rules",
    "disjoint_rules",
  ])
}

///|
test "can use a value admitted by different rule types" {
  let before = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"NUM":{"type":"integer","min":"4","max":"4","required":true},"ON":{"type":"boolean","required":true}}}
    ),
  )
  let after = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"NUM":{"type":"choice","choices":["5","+4"]},"ON":{"type":"text"}}}
    ),
  )
  let plan = @envledger.plan_rollout(before, after)
  let fixture = plan.fixture.unwrap()
  assert_eq(fixture, "NUM=\"+4\"\nON=\"false\"\n")
  assert_true(@envledger.audit(before, fixture).is_empty())
  assert_true(@envledger.audit(after, fixture).is_empty())
}
