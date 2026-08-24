///|
async fn repl(db : @lib.Connection) -> Bool {
  println("moonsql " + @lib.version() + " - pure MoonBit embedded SQL")
  println("Enter SQL or .help; terminate SQL with a semicolon.")
  let mut pending = ""
  let mut close_ok = true
  while true {
    @stdio.stdout.write(
      if pending.length() == 0 {
        "moonsql> "
      } else {
        "   ...> "
      },
    )
    match @stdio.stdin.read_until("\n") {
      None => {
        // EOF: run whatever was left, like a statement without a trailing `;`.
        if pending.length() > 0 {
          match db.run_line(pending.trim().to_owned()) {
            Ok(output) => println(output)
            Err(error) =>
              println("error:\{error.line}:\{error.column}: \{error.message}")
          }
        }
        break
      }
      Some(raw) => {
        let line = raw.trim().to_owned()
        if line.length() == 0 && pending.length() == 0 {
          continue
        }
        if pending.length() == 0 && line.length() > 0 && line[0] == '.' {
          let quitting = line == ".quit" || line == ".exit"
          match db.run_line(line) {
            Ok(output) => println(output)
            Err(error) => {
              println("error:\{error.line}:\{error.column}: \{error.message}")
              if quitting {
                close_ok = false
              }
            }
          }
          if quitting {
            break
          }
        } else {
          if pending.length() > 0 && line.length() > 0 && line[0] == '.' {
            println("error:1:1: dot command cannot interrupt pending SQL")
            continue
          }
          pending = pending + raw
          if !raw.has_suffix("\n") {
            pending = pending + "\n"
          }
          if @lib.sql_ready(pending) {
            match db.run_line(pending.trim().to_owned()) {
              Ok(output) => println(output)
              Err(error) =>
                println("error:\{error.line}:\{error.column}: \{error.message}")
            }
            pending = ""
          }
        }
      }
    }
  }
  match db.close_checked() {
    Ok(_) => close_ok
    Err(error) => {
      println("error:\{error.line}:\{error.column}: \{error.message}")
      false
    }
  }
}

///|
const VERSION : String = "0.1.1"

///|
const USAGE : String = "usage: moonsql [--file PATH] [--version] [--help]\n" +
  "       moonsql [--file PATH] --execute SQL\n" +
  "       moonsql [--file PATH] --read SCRIPT.sql\n" +
  "  --file PATH       open or create a database (default: moonsql.mdb)\n" +
  "  --execute, -e SQL execute one or more statements and exit\n" +
  "  --read FILE       execute a comment-aware SQL script and exit\n" +
  "  --json            emit stable columns/row-array JSON (non-interactive)\n" +
  "  --version         print the engine version and exit\n" +
  "  --help            print this message and exit"

///|
fn run_once(db : @lib.Connection, input : String, json : Bool) -> Bool {
  let mut ok = true
  let result = if json {
    db.execute_batch(input).map(@lib.query_results_to_json)
  } else {
    db.run_line(input)
  }
  match result {
    Ok(output) => if output.length() > 0 { println(output) }
    Err(error) => {
      println("error:\{error.line}:\{error.column}: \{error.message}")
      ok = false
    }
  }
  match db.close_checked() {
    Ok(_) => ()
    Err(error) => {
      println("error:\{error.line}:\{error.column}: \{error.message}")
      ok = false
    }
  }
  ok
}

///|
fn run_file_once(db : @lib.Connection, path : String, json : Bool) -> Bool {
  let mut loaded = true
  let source = @fs.read_file_to_string(path) catch {
    _ => {
      println("error:1:1: unable to read SQL file: " + path)
      loaded = false
      ""
    }
  }
  if loaded {
    run_once(db, source, json)
  } else {
    ignore(db.close_checked())
    false
  }
}

///|
async fn main {
  let args = @env.args()
  match @lib.resolve_cli_args(args) {
    Err("version") => println("moonsql " + VERSION)
    Err("help") => println(USAGE)
    Err(message) => {
      println("error: " + message)
      println(USAGE)
      @sys.exit(2)
    }
    Ok(config) => {
      let db = @lib.open(config.path)
      let ok = match config.action {
        InteractiveMode => repl(db)
        ExecuteMode(sql) => run_once(db, sql, config.json)
        ReadMode(path) => run_file_once(db, path, config.json)
      }
      if !ok {
        @sys.exit(1)
      }
    }
  }
}
