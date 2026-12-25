///|
/// One-based inclusive input positions sharing a configuration during deployment.
#derive(Eq, Debug, ToJson)
pub(all) struct ReleaseWindow {
  first : Int32
  last : Int32
}

///|
/// Adjacent windows share their boundary version. A blocked transition
/// invalidates the whole sequence, so no partial windows are returned.
#derive(ToJson)
pub(all) struct DeploymentSchedule {
  windows : Array[ReleaseWindow]
  blockers : Array[Finding]
}

///|
/// Cover the release order using the fewest contiguous windows. Each window
/// can share a single dotenv, and its last version accepts the next fixture.
/// Extending an interval can only remove solutions. Starting a later window
/// farther right cannot shorten its reachable end, so the longest feasible
/// prefix is optimal. An incompatible adjacent pair cannot be bridged.
pub fn plan_deployment(contracts : ArrayView[Contract]) -> DeploymentSchedule {
  let windows = []
  let blockers = []
  if contracts.is_empty() {
    return { windows, blockers, }
  }
  let mut first = 0
  for next in 1..<contracts.length() {
    let plan = plan_rollout_group(contracts[first:next + 1])
    if plan.blockers.is_empty() {
      continue
    }
    let pair = if first == next - 1 {
      plan
    } else {
      plan_rollout(contracts[next - 1], contracts[next])
    }
    for issue in pair.blockers {
      blockers.push({
        ..issue,
        message: "Versions \{next} and \{next + 1}: \{issue.message}",
      })
    }
    if !pair.blockers.is_empty() {
      return { windows: [], blockers, }
    }
    windows.push({ first: first + 1, last: next, })
    first = next - 1
  }
  windows.push({ first: first + 1, last: contracts.length(), })
  { windows, blockers, }
}
