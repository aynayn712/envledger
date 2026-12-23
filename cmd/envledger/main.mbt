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
  #|   envledger [--json] rollout BEFORE.json AFTER.json
  #|   envledger fixture BEFORE.json AFTER.json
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
fn run(
  command : String,
  first : String,
  second : String,
) -> Array[@ledger.Finding] raise CliError {
  match command {
    "check" =>
      @ledger.audit(
        load_contract(first, "contract"),
        load_file(second, "dotenv input"),
      )
    "diff" =>
      @ledger.breaking_changes(
        load_contract(first, "old contract"),
        load_contract(second, "new contract"),
      )
    "rollout" => rollout(first, second).blockers
    _ => raise InputError(usage)
  }
}

///|
fn rollout(
  first : String,
  second : String,
) -> @ledger.RolloutPlan raise CliError {
  @ledger.plan_rollout(
    load_contract(first, "old contract"),
    load_contract(second, "new contract"),
  )
}

///|
fn main {
  let args = arguments()
  let as_json = args.length() > 0 && args[0] == "--json"
  let params = if as_json { args[1:] } else { args[:] }
  match params {
    ["--help"] | ["-h"] => println(usage)
    ["fixture", first, second] if !as_json =>
      try rollout(first, second) catch {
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
    [command, first, second] =>
      try run(command, first, second) catch {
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
    _ => {
      write_error(usage)
      exit_code(2)
    }
  }
}
