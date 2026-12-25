///|
fn release(mode : String) -> @envledger.Contract raise {
  @envledger.parse_contract(
    "{\"version\":1,\"variables\":{\"FORMAT\":{\"type\":\"choice\",\"required\":true,\"choices\":[\{mode}]}}}",
  )
}

///|
test "three-way conflict can be bridged at the overlapping release" {
  let a = release("\"a\",\"b\"")
  let b = release("\"b\",\"c\"")
  let c = release("\"a\",\"c\"")
  let versions = [a, b, c]
  let result = @envledger.plan_deployment(versions[:])
  assert_true(result.blockers.is_empty())
  assert_eq(result.windows, [{ first: 1, last: 2, }, { first: 2, last: 3, }])
  for window in result.windows {
    let group = versions[window.first - 1:window.last]
    let sample = @envledger.plan_rollout_group(group).fixture.unwrap()
    for version in group {
      assert_true(@envledger.audit(version, sample).is_empty())
    }
  }
}

///|
test "blocked handoffs suppress partial schedules and hide contract values" {
  let a = release("\"private-alpha\"")
  let b = release("\"private-beta\"")
  let result = @envledger.plan_deployment([a, a, b])
  assert_true(result.windows.is_empty())
  assert_eq(result.blockers[0].key, "FORMAT")
  assert_eq(
    result.blockers[0].message,
    "Versions 2 and 3: No value satisfies both contracts",
  )
  assert_true(@envledger.plan_deployment([]).windows.is_empty())
  assert_eq(@envledger.plan_deployment([a]).windows, [{ first: 1, last: 1, }])
}

///|
test "shortest window cover matches a dynamic program for 2401 ordered deployments" {
  let catalog = [
    "\"a\"", "\"b\"", "\"c\"", "\"a\",\"b\"", "\"a\",\"c\"", "\"b\",\"c\"", "\"a\",\"b\",\"c\"",
  ].map(mode => release(mode))
  for a in catalog {
    for b in catalog {
      for c in catalog {
        for d in catalog {
          let versions = [a, b, c, d]
          // Enumerate actual values on all intervals, independent of the solver.
          let costs = [0, 10, 10, 10]
          for end in 1..<4 {
            for start in 0..<end {
              let feasible = ["a", "b", "c"]
                .iter()
                .any(value => {
                  versions[start:end + 1]
                  .iter()
                  .all(v => @envledger.audit(v, "FORMAT=\{value}").is_empty())
                })
              if feasible {
                costs[end] = Int32::min(costs[end], costs[start] + 1)
              }
            }
          }
          let result = @envledger.plan_deployment(versions[:])
          assert_eq(result.blockers.is_empty(), costs[3] < 10)
          if costs[3] < 10 {
            assert_eq(result.windows.length(), costs[3])
            let mut cursor = 1
            for window in result.windows {
              assert_eq(window.first, cursor)
              assert_true(window.last > cursor)
              assert_true(
                @envledger.plan_rollout_group(versions[cursor - 1:window.last]).blockers.is_empty(),
              )
              cursor = window.last
            }
            assert_eq(cursor, 4)
          } else {
            assert_true(result.windows.is_empty())
          }
        }
      }
    }
  }
}
