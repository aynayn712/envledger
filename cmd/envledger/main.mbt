///|
extern "js" fn arguments() -> FixedArray[String] =
  #| () => process.argv.slice(2)

///|
extern "js" fn read_file(path : String) -> String =
  #| path => {
  #|   try {
  #|     const bytes = process.getBuiltinModule('fs').readFileSync(path);
  #|     return '\u0000' + new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  #|   } catch {
  #|     return '';
  #|   }
  #| }

///|
extern "js" fn write_error(message : String) -> Unit =
  #| message => console.error(message)

///|
extern "js" fn write_output(message : String) -> Unit =
  #| message => { process.stdout.write(message); }

///|
extern "js" fn exit_code(code : Int32) -> Unit =
  #| code => { process.exitCode = code; }

///|
let usage : String =
  #| Usage:
  #|   envledger [--json] check CONTRACT.json INPUT.env
  #|   envledger [--json] diff BEFORE.json AFTER.json
  #|   envledger [--json] rollout FIRST.json SECOND.json [MORE.json ...]
  #|   envledger [--json] schedule FIRST.json SECOND.json [MORE.json ...]
  #|   envledger fixture FIRST.json SECOND.json [MORE.json ...]
  #| Exit codes: 0 clean, 1 findings, 2 invalid input or usage.

///|
suberror CliError {
  InputError(String)
}

///|
fn load_file(path : String, label : String) -> String raise CliError {
  let text = read_file(path)
  if text.is_empty() {
    raise InputError("Could not read \{label} as UTF-8")
  }
  text[1:].to_owned()
}

///|
fn load_contract(
  path : String,
  label : String,
) -> @ledger.Contract raise CliError {
  let input = load_file(path, label)
  @ledger.parse_contract(input) catch {
    @ledger.InvalidContract(message) => raise InputError("\{label}: \{message}")
  }
}

///|
fn run(params : ArrayView[String]) -> Array[@ledger.Finding] raise CliError {
  match params {
    ["check", first, second] =>
      @ledger.audit(
        load_contract(first, "contract"),
        load_file(second, "dotenv input"),
      )
    ["diff", first, second] =>
      @ledger.breaking_changes(
        load_contract(first, "old contract"),
        load_contract(second, "new contract"),
      )
    ["rollout", _, _, ..] => rollout(params[1:]).blockers
    _ => raise InputError(usage)
  }
}

///|
fn load_versions(
  paths : ArrayView[String],
) -> Array[@ledger.Contract] raise CliError {
  let contracts = []
  for index, path in paths {
    contracts.push(load_contract(path, "contract \{index + 1}"))
  }
  contracts
}

///|
fn rollout(paths : ArrayView[String]) -> @ledger.RolloutPlan raise CliError {
  @ledger.plan_rollout_group(load_versions(paths)[:])
}

///|
fn main {
  let args = arguments()
  let as_json = args.length() > 0 && args[0] == "--json"
  let params = if as_json { args[1:] } else { args[:] }
  match params {
    ["--help"] | ["-h"] => println(usage)
    ["schedule", _, _, ..] =>
      try load_versions(params[1:]) catch {
        InputError(message) => {
          write_error(message)
          exit_code(2)
        }
      } noraise {
        versions => {
          let schedule = @ledger.plan_deployment(versions[:])
          if as_json {
            println(@json.to_json(schedule).stringify())
          } else {
            for window in schedule.windows {
              println(
                "Shared configuration for versions \{window.first}..\{window.last}",
              )
            }
            for item in schedule.blockers {
              println("\{item.code} \{item.key}: \{item.message}")
            }
          }
          if !schedule.blockers.is_empty() {
            exit_code(1)
          }
        }
      }
    ["fixture", _, _, ..] if !as_json =>
      try rollout(params[1:]) catch {
        InputError(message) => {
          write_error(message)
          exit_code(2)
        }
      } noraise {
        plan =>
          match plan.fixture {
            Some(text) => write_output(text)
            None => {
              write_error(
                "No shared configuration. Run rollout to see blockers.",
              )
              exit_code(1)
            }
          }
      }
    _ =>
      try run(params) catch {
        InputError(message) => {
          write_error(message)
          exit_code(2)
        }
      } noraise {
        findings => {
          if as_json {
            println(@json.to_json(findings).stringify())
          } else if findings.is_empty() {
            println("No findings.")
          } else {
            for finding in findings {
              let key = if finding.key.is_empty() {
                ""
              } else {
                " \{finding.key}"
              }
              let location = match finding.line {
                Some(line) => " (line \{line})"
                None => ""
              }
              println("\{finding.code}\{key}\{location}: \{finding.message}")
            }
          }
          if !findings.is_empty() {
            exit_code(1)
          }
        }
      }
  }
}
