///|
test "dotenv supports BOM, CRLF, export, escapes and hashes in values" {
  let c = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"URL":{"type":"choice","choices":["https://example.invalid/?x=a=b#tag"]},"LABEL":{"type":"choice","choices":["第一行\n第二行"]},"LITERAL":{"type":"choice","choices":["a # b"]}}}
    ),
  )
  let input = "\u{feff}# example\r\nexport URL=https://example.invalid/?x=a=b#tag # comment\r\nLABEL=\"第一行\\n第二行\"\r\nLITERAL='a # b'\r\n"
  assert_true(@envledger.audit(c, input).is_empty())
}

///|
test "reports stable ordered diagnostics and line locations without values" {
  let c = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"PORT":{"type":"integer","min":"1","max":"65535"},"NEEDED":{"type":"text","required":true},"MODE":{"type":"choice","choices":["test"]},"FLAG":{"type":"boolean"}}}
    ),
  )
  let input = "PORT=99999\nPORT=not-for-logs\nFLAG='bad\nMODE=keep-out-of-logs\nNOT_DECLARED=also-private\nnot an assignment\n"
  let findings = @envledger.audit(c, input)
  assert_eq(findings.map(f => f.code), [
    "duplicate_key", "invalid_value_syntax", "invalid_assignment", "invalid_value",
    "missing_required", "invalid_value", "unknown_key",
  ])
  assert_eq(findings.map(f => f.line), [
    Some(2),
    Some(3),
    Some(6),
    Some(4),
    None,
    Some(1),
    Some(5),
  ])
  for f in findings {
    assert_false(f.message.contains("logs"))
    assert_false(f.message.contains("99999"))
    assert_false(f.message.contains("private"))
  }
}

///|
test "finds a duplicate even if its first assignment has invalid syntax" {
  let c = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"FLAG":{"type":"boolean"},"LABEL":{"type":"text"}}}
    ),
  )
  let findings = @envledger.audit(
    c, "FLAG=\"unclosed\nFLAG=true\nLABEL=before\u{0}after\n",
  )
  assert_eq(findings.map(f => f.code), [
    "invalid_value_syntax", "duplicate_key", "invalid_value_syntax",
  ])
  assert_eq(findings.map(f => f.line), [Some(1), Some(2), Some(3)])
  assert_false(findings[2].message.contains("before"))
}

///|
test "integer endpoints are exact and unknown fields fail closed" {
  let c = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"X":{"type":"integer","min":"-9223372036854775808","max":"9223372036854775807"}}}
    ),
  )
  for v in ["-9223372036854775808", "9223372036854775807", "0", "+7"] {
    assert_true(@envledger.audit(c, "X=\{v}").is_empty())
  }
  for v in ["9223372036854775808", "0xff", "1.0", "", "--7"] {
    assert_eq(@envledger.audit(c, "X=\{v}")[0].code, "invalid_value")
  }
  assert_eq(@envledger.audit(c, "X=0\nTYPO=1")[0].code, "unknown_key")
}
