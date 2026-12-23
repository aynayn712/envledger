///|
test "contract accepts all supported rules" {
  let contract = @envledger.parse_contract(
    (
      #|{"version":1,"variables":{"TOKEN":{"type":"text","required":true},"DEBUG":{"type":"boolean"},"PORT":{"type":"integer","min":"1","max":"65535"},"MODE":{"type":"choice","choices":["dev","prod"]}}}
    ),
  )
  assert_true(
    @envledger.audit(
      contract, "TOKEN=example\nDEBUG=false\nPORT=443\nMODE=prod",
    ).is_empty(),
  )
}

///|
test "contract rejects ambiguous and out-of-range rules" {
  let invalid = [
    "{\"version\":2,\"variables\":{}}", "{\"version\":1,\"variables\":{\"PORT\":{\"type\":\"integer\",\"min\":\"9223372036854775808\"}}}",
    "{\"version\":1,\"variables\":{\"PORT\":{\"type\":\"integer\",\"min\":\"2\",\"max\":\"1\"}}}",
    "{\"version\":1,\"variables\":{\"PORT\":{\"type\":\"integer\",\"max\":10}}}",
    "{\"version\":1,\"variables\":{\"PORT\":{\"type\":\"text\",\"min\":\"1\"}}}",
    "{\"version\":1,\"variables\":{\"X\":{\"type\":\"text\",\"required\":\"true\"}}}",
    "{\"version\":1,\"variables\":{\"X\":{\"type\":\"text\",\"type\":\"boolean\"}}}",
    "{\"version\":1,\"variables\":{\"X\":{\"type\":\"choice\",\"choices\":[\"a\",\"a\"]}}}",
    "{\"version\":1,\"variables\":{\"X\":{\"type\":\"choice\",\"choices\":[\"\\u0000\"]}}}",
    "{\"version\":1,\"variables\":{\"9bad\":{\"type\":\"text\"}}}",
  ]
  for text in invalid {
    try @envledger.parse_contract(text) catch {
      _ => ()
    } noraise {
      _ => fail("Expected invalid contract")
    }
  }
}
