///|
test "lists each incompatible key change" {
  let old = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"OLD":{"type":"text"},"MODE":{"type":"choice","choices":["a","b"]},"SWITCH":{"type":"boolean"},"PORT":{"type":"integer"}}}
    ),
  )
  let next = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"MODE":{"type":"choice","choices":["a"],"required":true},"NEW":{"type":"text","required":true},"SWITCH":{"type":"text"},"PORT":{"type":"integer","min":"1"}}}
    ),
  )
  let findings = @envledger.breaking_changes(old, next)
  assert_eq(findings.map(f => f.code), [
    "now_required", "removed_choice", "new_required", "removed_key", "narrowed_range",
    "changed_type",
  ])
}

///|
test "widened contract accepts every member of a previously valid sample set" {
  let old = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"X":{"type":"integer","required":true,"min":"-2","max":"2"},"MODE":{"type":"choice","choices":["dev","test"]}}}
    ),
  )
  let next = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"X":{"type":"integer","min":"-3"},"MODE":{"type":"choice","choices":["prod","test","dev"]},"EXTRA":{"type":"boolean"}}}
    ),
  )
  assert_true(@envledger.breaking_changes(old, next).is_empty())
  assert_false(@envledger.breaking_changes(next, old).is_empty())
  for i in -2..<3 {
    for mode in ["dev", "test"] {
      let input = "X=\{i}\nMODE=\{mode}"
      assert_true(@envledger.audit(old, input).is_empty())
      assert_true(@envledger.audit(next, input).is_empty())
    }
  }
}
