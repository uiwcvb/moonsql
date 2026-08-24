///|
/// Version of the moonsql engine, kept in sync with moon.mod's `version`.
pub fn version() -> String {
  "0.1.1"
}

///|
/// Work selected by the native command line. Keeping this parser in the
/// portable library makes automation behavior testable on every backend.
pub(all) enum CliAction {
  InteractiveMode
  ExecuteMode(String)
  ReadMode(String)
} derive(Eq, Debug)

///|
pub(all) struct CliConfig {
  path : String
  action : CliAction
  json : Bool
} derive(Eq, Debug)

///|
fn next_cli_value(
  args : Array[String],
  index : Int,
  option : String,
) -> Result[String, String] {
  if index + 1 >= args.length() {
    Err("missing value after " + option)
  } else {
    Ok(args[index + 1])
  }
}

///|
/// Parse native CLI arguments. Exactly one of interactive mode, `--execute`,
/// or `--read` may be selected; `--file` is orthogonal to the action.
pub fn resolve_cli_args(args : Array[String]) -> Result[CliConfig, String] {
  let mut path = "moonsql.mdb"
  let mut action = InteractiveMode
  let mut json = false
  let mut i = 1
  while i < args.length() {
    match args[i] {
      "--version" | "-v" => return Err("version")
      "--help" | "-h" => return Err("help")
      "--file" => {
        path = match next_cli_value(args, i, "--file") {
          Ok(value) => value
          Err(problem) => return Err(problem)
        }
        i = i + 1
      }
      "--execute" | "-e" => {
        if action != InteractiveMode {
          return Err("only one of --execute or --read may be supplied")
        }
        action = ExecuteMode(
          match next_cli_value(args, i, "--execute") {
            Ok(value) => value
            Err(problem) => return Err(problem)
          },
        )
        i = i + 1
      }
      "--read" => {
        if action != InteractiveMode {
          return Err("only one of --execute or --read may be supplied")
        }
        action = ReadMode(
          match next_cli_value(args, i, "--read") {
            Ok(value) => value
            Err(problem) => return Err(problem)
          },
        )
        i = i + 1
      }
      "--json" => json = true
      other => return Err("unknown argument: " + other)
    }
    i = i + 1
  }
  if json && action == InteractiveMode {
    return Err("--json requires --execute or --read")
  }
  Ok({ path, action, json })
}

///|
/// Resolve the database path from CLI args. `Err("version")`/`Err("help")`
/// request the banner, other errors are usage mistakes. New code should use
/// `resolve_cli_args` when it needs the selected action.
pub fn resolve_args(args : Array[String]) -> Result[String, String] {
  match resolve_cli_args(args) {
    Ok(config) => Ok(config.path)
    Err(problem) => Err(problem)
  }
}

///|
struct Table {
  columns : Array[Column]
  rows : BTree
}

///|
pub struct Connection {
  path : String
  mut tables : Map[String, Table]
  mut closed : Bool
  mut dirty : Bool
  mut storage_error : String?
  mut recovery_source : String?
}

///|
pub fn open(path : String) -> Connection {
  let db : Connection = {
    path,
    tables: Map([]),
    closed: false,
    dirty: false,
    storage_error: None,
    recovery_source: None,
  }
  if path != ":memory:" {
    let candidates = [
      (temporary_database_path(path), "temporary file"),
      (path, "primary file"),
      (backup_database_path(path), "backup file"),
    ]
    let mut found = false
    let mut last_error = ""
    for candidate in candidates {
      if @fs.path_exists(candidate.0) {
        found = true
        match read_checked_database(candidate.0) {
          Ok(tables) => {
            db.tables = tables
            if candidate.1 != "primary file" {
              db.recovery_source = Some(candidate.1)
              db.dirty = true
            }
            return db
          }
          Err(message) => last_error = candidate.1 + ": " + message
        }
      }
    }
    if found {
      db.storage_error = Some(last_error)
    }
  }
  db
}

///|
pub fn Connection::close(self : Connection) -> Unit {
  ignore(self.close_checked())
}

///|
/// Flush and close while preserving write failures for applications and CLIs.
/// Repeated calls are idempotent.
pub fn Connection::close_checked(self : Connection) -> Result[Unit, SqlError] {
  if self.closed {
    return Ok(())
  }
  let flushed = self.flush()
  self.closed = true
  flushed
}

///|
fn table_index(table : Table, name : String) -> Int? {
  for i = 0; i < table.columns.length(); i = i + 1 {
    if table.columns[i].name == name {
      return Some(i)
    }
  }
  None
}

///|
fn aggregate_column(projection : Projection) -> String? {
  match projection {
    CountColumn(column)
    | SumColumn(column)
    | AvgColumn(column)
    | MinColumn(column)
    | MaxColumn(column) => Some(column)
    AliasedProjection(inner, _) => aggregate_column(inner)
    _ => None
  }
}

///|
fn is_scalar_aggregate(projection : Projection) -> Bool {
  match projection {
    CountAll | AggregateColumns(_) => true
    AliasedProjection(inner, _) => is_scalar_aggregate(inner)
    _ => aggregate_column(projection) is Some(_)
  }
}

///|
fn checked_integer_sum(left : Int64, right : Int64) -> Int64? {
  let maximum = 9223372036854775807L
  let minimum = -9223372036854775807L - 1L
  if right > 0L && left > maximum - right {
    None
  } else if right < 0L && left < minimum - right {
    None
  } else {
    Some(left + right)
  }
}

///|
fn scalar_aggregate_result(
  projection : Projection,
  table : Table,
  selected : Array[Array[Value]],
  limit : Int?,
  offset : Int,
) -> Result[QueryResult, SqlError] {
  match projection {
    AliasedProjection(inner, heading) => {
      let result = match
        scalar_aggregate_result(inner, table, selected, limit, offset) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      result.columns[0] = heading
      return Ok(result)
    }
    _ => ()
  }
  let heading = format_projection(projection)
  let include_row = offset == 0 &&
    (match limit {
      Some(0) => false
      _ => true
    })
  if !include_row {
    return Ok({ columns: [heading], rows: [] })
  }
  if projection is CountAll {
    return Ok({
      columns: [heading],
      rows: [[Integer(selected.length().to_int64())]],
    })
  }
  match projection {
    AggregateColumns(aggregates) => {
      let columns : Array[String] = []
      let values : Array[Value] = []
      for aggregate in aggregates {
        if !is_scalar_aggregate(aggregate) || aggregate is AggregateColumns(_) {
          return Err({
            message: "invalid nested aggregate projection",
            line: 1,
            column: 1,
          })
        }
        let result = match
          scalar_aggregate_result(aggregate, table, selected, None, 0) {
          Ok(value) => value
          Err(problem) => return Err(problem)
        }
        columns.push(result.columns[0])
        values.push(result.rows[0][0])
      }
      return Ok({ columns, rows: [values] })
    }
    _ => ()
  }
  let column = aggregate_column(projection).unwrap()
  let index = match table_index(table, column) {
    Some(value) => value
    None =>
      return Err({
        message: "unknown aggregate column: " + column,
        line: 1,
        column: 1,
      })
  }
  let data_type = table.columns[index].data_type
  if (projection is SumColumn(_) || projection is AvgColumn(_)) &&
    data_type == TextType {
    return Err({
      message: heading + " requires an INTEGER or REAL column",
      line: 1,
      column: 1,
    })
  }
  let value = match projection {
    CountColumn(_) => {
      let mut count = 0L
      for row in selected {
        if row[index] != Null {
          count = count + 1L
        }
      }
      Integer(count)
    }
    SumColumn(_) =>
      match data_type {
        IntegerType => {
          let mut total = 0L
          let mut present = false
          for row in selected {
            match row[index] {
              Integer(number) => {
                total = match checked_integer_sum(total, number) {
                  Some(next) => next
                  None =>
                    return Err({
                      message: "integer overflow in " + heading,
                      line: 1,
                      column: 1,
                    })
                }
                present = true
              }
              Null => ()
              _ => ()
            }
          }
          if present {
            Integer(total)
          } else {
            Null
          }
        }
        RealType => {
          let mut total = 0.0
          let mut present = false
          for row in selected {
            match row[index] {
              Real(number) => {
                total = total + number
                present = true
              }
              Integer(number) => {
                total = total + number.to_double()
                present = true
              }
              Null => ()
              _ => ()
            }
          }
          if present {
            Real(total)
          } else {
            Null
          }
        }
        TextType => Null
      }
    AvgColumn(_) => {
      let mut total = 0.0
      let mut count = 0L
      for row in selected {
        match row[index] {
          Integer(number) => {
            total = total + number.to_double()
            count = count + 1L
          }
          Real(number) => {
            total = total + number
            count = count + 1L
          }
          Null => ()
          _ => ()
        }
      }
      if count == 0L {
        Null
      } else {
        Real(total / count.to_double())
      }
    }
    MinColumn(_) | MaxColumn(_) => {
      let mut best : Value? = None
      let minimum = projection is MinColumn(_)
      for row in selected {
        let candidate = row[index]
        if candidate != Null {
          match best {
            None => best = Some(candidate)
            Some(current) => {
              let comparison = value_compare(candidate, current)
              if (minimum && comparison < 0) || (!minimum && comparison > 0) {
                best = Some(candidate)
              }
            }
          }
        }
      }
      best.unwrap_or(Null)
    }
    _ => Null
  }
  Ok({ columns: [heading], rows: [[value]] })
}

///|
fn eval(
  expr : Expr,
  table : Table,
  row : Array[Value],
) -> Result[Value, SqlError] {
  match expr {
    Literal(v) => Ok(v)
    ColumnRef(name) =>
      match table_index(table, name) {
        Some(i) => Ok(row[i])
        None => Err({ message: "unknown column: " + name, line: 1, column: 1 })
      }
    NotExpr(inner) =>
      match eval(inner, table, row) {
        Ok(Null) => Ok(Null)
        Ok(value) => Ok(Integer(if truthy(value) { 0L } else { 1L }))
        Err(problem) => Err(problem)
      }
    Binary(left, And, right) => {
      let left_value = match eval(left, table, row) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      if left_value != Null && !truthy(left_value) {
        return Ok(Integer(0L))
      }
      match (left_value, eval(right, table, row)) {
        (_, Err(problem)) => Err(problem)
        (Null, Ok(Null)) => Ok(Null)
        (Null, Ok(value)) =>
          if truthy(value) {
            Ok(Null)
          } else {
            Ok(Integer(0L))
          }
        (_, Ok(Null)) => Ok(Null)
        (_, Ok(value)) => Ok(Integer(if truthy(value) { 1L } else { 0L }))
      }
    }
    Binary(left, Or, right) => {
      let left_value = match eval(left, table, row) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      if left_value != Null && truthy(left_value) {
        return Ok(Integer(1L))
      }
      match (left_value, eval(right, table, row)) {
        (_, Err(problem)) => Err(problem)
        (Null, Ok(Null)) => Ok(Null)
        (Null, Ok(value)) =>
          if truthy(value) {
            Ok(Integer(1L))
          } else {
            Ok(Null)
          }
        (_, Ok(Null)) => Ok(Null)
        (_, Ok(value)) => Ok(Integer(if truthy(value) { 1L } else { 0L }))
      }
    }
    Binary(left, Is, _) =>
      match eval(left, table, row) {
        Ok(value) => Ok(Integer(if value == Null { 1L } else { 0L }))
        Err(problem) => Err(problem)
      }
    Binary(left, IsNot, _) =>
      match eval(left, table, row) {
        Ok(value) => Ok(Integer(if value == Null { 0L } else { 1L }))
        Err(problem) => Err(problem)
      }
    Binary(left, Like, right) | Binary(left, NotLike, right) => {
      let left_value = match eval(left, table, row) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      let right_value = match eval(right, table, row) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      match (left_value, right_value) {
        (Null, _) | (_, Null) => Ok(Null)
        (Text(text), Text(pattern)) => {
          let matched = sql_like_matches(text, pattern)
          let yes = if expr is Binary(_, NotLike, _) {
            !matched
          } else {
            matched
          }
          Ok(Integer(if yes { 1L } else { 0L }))
        }
        _ => Err({ message: "LIKE requires TEXT operands", line: 1, column: 1 })
      }
    }
    InList(left, values, negated) => {
      let left_value = match eval(left, table, row) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      if left_value == Null {
        return Ok(Null)
      }
      let mut saw_null = false
      for value in values {
        let candidate = match eval(value, table, row) {
          Ok(value) => value
          Err(problem) => return Err(problem)
        }
        if candidate == Null {
          saw_null = true
        } else if !values_comparable(left_value, candidate) {
          return Err({
            message: "cannot compare " +
            value_type_name(left_value) +
            " with " +
            value_type_name(candidate),
            line: 1,
            column: 1,
          })
        } else if value_compare(left_value, candidate) == 0 {
          return Ok(Integer(if negated { 0L } else { 1L }))
        }
      }
      if saw_null {
        Ok(Null)
      } else {
        Ok(Integer(if negated { 1L } else { 0L }))
      }
    }
    Between(value, lower, upper, negated) => {
      let expanded = Binary(
        Binary(value, Ge, lower),
        And,
        Binary(value, Le, upper),
      )
      eval(if negated { NotExpr(expanded) } else { expanded }, table, row)
    }
    Binary(left, op, right) => {
      let left_value = match eval(left, table, row) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      let right_value = match eval(right, table, row) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      if left_value == Null || right_value == Null {
        return Ok(Null)
      }
      if !values_comparable(left_value, right_value) {
        return Err({
          message: "cannot compare " +
          value_type_name(left_value) +
          " with " +
          value_type_name(right_value),
          line: 1,
          column: 1,
        })
      }
      let c = value_compare(left_value, right_value)
      let yes = match op {
        Eq => c == 0
        Ne => c != 0
        Lt => c < 0
        Gt => c > 0
        Le => c <= 0
        Ge => c >= 0
        _ => false
      }
      Ok(Integer(if yes { 1L } else { 0L }))
    }
  }
}

///|
/// Match SQL LIKE using Unicode scalar values. `%` consumes zero or more
/// characters and `_` consumes exactly one. Backtracking remembers only the
/// latest `%`, so matching uses constant auxiliary space.
fn sql_like_matches(text : String, pattern : String) -> Bool {
  let text_chars = text.to_array()
  let pattern_chars = pattern.to_array()
  let mut text_index = 0
  let mut pattern_index = 0
  let mut star_index = -1
  let mut retry_text_index = 0
  while text_index < text_chars.length() {
    if pattern_index < pattern_chars.length() &&
      (
        pattern_chars[pattern_index] == '_' ||
        pattern_chars[pattern_index] == text_chars[text_index]
      ) {
      text_index = text_index + 1
      pattern_index = pattern_index + 1
    } else if pattern_index < pattern_chars.length() &&
      pattern_chars[pattern_index] == '%' {
      star_index = pattern_index
      pattern_index = pattern_index + 1
      retry_text_index = text_index
    } else if star_index >= 0 {
      pattern_index = star_index + 1
      retry_text_index = retry_text_index + 1
      text_index = retry_text_index
    } else {
      return false
    }
  }
  while pattern_index < pattern_chars.length() &&
        pattern_chars[pattern_index] == '%' {
    pattern_index = pattern_index + 1
  }
  pattern_index == pattern_chars.length()
}

///|
fn truthy(v : Value) -> Bool {
  match v {
    Integer(x) => x != 0L
    Real(x) => x != 0.0
    Text(x) => x.length() > 0
    Null => false
  }
}

///|
fn expression_type(expr : Expr, table : Table) -> Result[DataType?, SqlError] {
  match expr {
    Literal(Integer(_)) => Ok(Some(IntegerType))
    Literal(Real(_)) => Ok(Some(RealType))
    Literal(Text(_)) => Ok(Some(TextType))
    Literal(Null) => Ok(None)
    ColumnRef(name) =>
      match table_index(table, name) {
        Some(index) => Ok(Some(table.columns[index].data_type))
        None => Err({ message: "unknown column: " + name, line: 1, column: 1 })
      }
    NotExpr(inner) =>
      match expression_type(inner, table) {
        Err(problem) => Err(problem)
        Ok(_) => Ok(Some(IntegerType))
      }
    InList(left, values, _) => {
      let left_type = match expression_type(left, table) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      for value in values {
        let candidate_type = match expression_type(value, table) {
          Ok(value) => value
          Err(problem) => return Err(problem)
        }
        match (left_type, candidate_type) {
          (None, _) | (_, None) => ()
          (Some(TextType), Some(TextType)) => ()
          (Some(IntegerType), Some(IntegerType))
          | (Some(IntegerType), Some(RealType))
          | (Some(RealType), Some(IntegerType))
          | (Some(RealType), Some(RealType)) => ()
          (Some(left), Some(right)) =>
            return Err({
              message: "cannot compare " +
              type_name(left) +
              " with " +
              type_name(right) +
              " in IN list",
              line: 1,
              column: 1,
            })
        }
      }
      Ok(Some(IntegerType))
    }
    Between(value, lower, upper, _) => {
      let expanded = Binary(
        Binary(value, Ge, lower),
        And,
        Binary(value, Le, upper),
      )
      expression_type(expanded, table)
    }
    Binary(left, op, right) => {
      let left_type = match expression_type(left, table) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      let right_type = match expression_type(right, table) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      if op == Like || op == NotLike {
        match (left_type, right_type) {
          (Some(TextType), Some(TextType)) | (None, _) | (_, None) => ()
          _ =>
            return Err({
              message: "LIKE requires TEXT operands",
              line: 1,
              column: 1,
            })
        }
      } else if op != And && op != Or && op != Is && op != IsNot {
        match (left_type, right_type) {
          (Some(TextType), Some(TextType)) => ()
          (Some(IntegerType), Some(IntegerType))
          | (Some(IntegerType), Some(RealType))
          | (Some(RealType), Some(IntegerType))
          | (Some(RealType), Some(RealType)) => ()
          (None, _) | (_, None) => ()
          (Some(left), Some(right)) =>
            return Err({
              message: "cannot compare " +
              type_name(left) +
              " with " +
              type_name(right),
              line: 1,
              column: 1,
            })
        }
      }
      Ok(Some(IntegerType))
    }
  }
}

///|
fn validate_filter(filter : Expr?, table : Table) -> Result[Unit, SqlError] {
  match filter {
    None => Ok(())
    Some(expr) => expression_type(expr, table).map(fn(_) { () })
  }
}

///|
fn matches(
  filter : Expr?,
  table : Table,
  row : Array[Value],
) -> Result[Bool, SqlError] {
  match filter {
    None => Ok(true)
    Some(e) =>
      match eval(e, table, row) {
        Ok(value) => Ok(truthy(value))
        Err(problem) => Err(problem)
      }
  }
}

///|
/// Collision-free key for one typed projected row. Length-prefixing TEXT keeps
/// separators inside values unambiguous; numeric variants remain distinct.
fn distinct_row_key(row : Array[Value]) -> String {
  let key = StringBuilder::new()
  for value in row {
    match value {
      Integer(number) => key.write_string("I" + number.to_string() + ";")
      Real(number) => {
        key.write_char('R')
        key.write_string(if number == 0.0 { "0" } else { number.to_string() })
        key.write_char(';')
      }
      Text(text) => {
        key.write_string("T" + text.length().to_string() + ":")
        key.write_string(text)
        key.write_char(';')
      }
      Null => key.write_string("N;")
    }
  }
  key.to_string()
}

///|
/// Validate all column-level UNIQUE constraints against a prospective complete
/// table image. SQL permits multiple NULL values in a UNIQUE column. Because
/// INSERT and UPDATE call this before mutating the B+Tree, a conflict rejects
/// the entire statement rather than exposing a partially modified table.
fn validate_unique_rows(
  table_name : String,
  columns : Array[Column],
  rows : Array[Array[Value]],
) -> Result[Unit, SqlError] {
  for column_index, column in columns.iter2() {
    if column.unique {
      let seen : Map[String, Unit] = Map([])
      for row in rows {
        let value = row[column_index]
        if value != Null {
          let key = distinct_row_key([value])
          if seen.contains(key) {
            return Err({
              message: "UNIQUE constraint failed: " +
              table_name +
              "." +
              column.name,
              line: 1,
              column: 1,
            })
          }
          seen[key] = ()
        }
      }
    }
  }
  Ok(())
}

///|
fn empty_result() -> QueryResult {
  { columns: [], rows: [] }
}

///|
fn Connection::get_table(
  self : Connection,
  name : String,
) -> Result[Table, SqlError] {
  match self.tables.get(name) {
    Some(t) => Ok(t)
    None => Err({ message: "no such table: " + name, line: 1, column: 1 })
  }
}

///|
fn Connection::create_table_statement(
  self : Connection,
  name : String,
  columns : Array[Column],
  if_not_exists : Bool,
) -> Result[QueryResult, SqlError] {
  if self.tables.contains(name) {
    if if_not_exists {
      return Ok(empty_result())
    }
    return Err({ message: "table already exists: " + name, line: 1, column: 1 })
  }
  for i, column in columns.iter2() {
    for previous = 0; previous < i; previous = previous + 1 {
      if columns[previous].name == column.name {
        return Err({
          message: "duplicate column: " + column.name,
          line: 1,
          column: 1,
        })
      }
    }
  }
  self.tables[name] = { columns, rows: BTree::new() }
  Ok(empty_result())
}

///|
fn Connection::alter_table_add_column_statement(
  self : Connection,
  name : String,
  column : Column,
) -> Result[QueryResult, SqlError] {
  let table = match self.get_table(name) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  if table_index(table, column.name) is Some(_) {
    return Err({
      message: "duplicate column: " + column.name,
      line: 1,
      column: 1,
    })
  }
  let backfill = column.default_value.unwrap_or(Null)
  if !column.nullable && backfill == Null && table.rows.rows().length() > 0 {
    return Err({
      message: "NOT NULL column requires a non-NULL default for existing rows",
      line: 1,
      column: 1,
    })
  }
  // Build the complete replacement first. Existing rows receive the declared
  // default (or NULL), so schema and rows change together from the caller's view.
  let replaced : Array[(Int64, Array[Value])] = []
  for pair in table.rows.rows() {
    let row = pair.1.copy()
    row.push(backfill)
    replaced.push((pair.0, row))
  }
  let prospective = replaced.map(fn(pair) { pair.1 })
  let prospective_columns = table.columns.copy()
  prospective_columns.push(column)
  match validate_unique_rows(name, prospective_columns, prospective) {
    Ok(_) => ()
    Err(problem) => return Err(problem)
  }
  table.rows.replace(replaced)
  table.columns.push(column)
  Ok(empty_result())
}

///|
fn Connection::alter_table_drop_column_statement(
  self : Connection,
  name : String,
  column_name : String,
) -> Result[QueryResult, SqlError] {
  let table = match self.get_table(name) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  let index = match table_index(table, column_name) {
    Some(value) => value
    None =>
      return Err({
        message: "unknown column: " + column_name,
        line: 1,
        column: 1,
      })
  }
  if table.columns.length() == 1 {
    return Err({
      message: "cannot drop the only column in table: " + name,
      line: 1,
      column: 1,
    })
  }
  // Build every replacement row and the replacement schema before exposing
  // either mutation. Row keys remain stable across this schema migration.
  let replacement_columns : Array[Column] = []
  for i, column in table.columns.iter2() {
    if i != index {
      replacement_columns.push(column)
    }
  }
  let replacement_rows : Array[(Int64, Array[Value])] = []
  for pair in table.rows.rows() {
    let row : Array[Value] = []
    for i, value in pair.1.iter2() {
      if i != index {
        row.push(value)
      }
    }
    replacement_rows.push((pair.0, row))
  }
  table.rows.replace(replacement_rows)
  table.columns.clear()
  for column in replacement_columns {
    table.columns.push(column)
  }
  Ok(empty_result())
}

///|
fn Connection::alter_table_rename_statement(
  self : Connection,
  name : String,
  new_name : String,
) -> Result[QueryResult, SqlError] {
  let table = match self.get_table(name) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  if name == new_name {
    return Ok(empty_result())
  }
  if self.tables.contains(new_name) {
    return Err({
      message: "table already exists: " + new_name,
      line: 1,
      column: 1,
    })
  }
  self.tables.remove(name)
  self.tables[new_name] = table
  Ok(empty_result())
}

///|
fn Connection::alter_table_rename_column_statement(
  self : Connection,
  name : String,
  old_name : String,
  new_name : String,
) -> Result[QueryResult, SqlError] {
  let table = match self.get_table(name) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  let index = match table_index(table, old_name) {
    Some(value) => value
    None =>
      return Err({ message: "unknown column: " + old_name, line: 1, column: 1 })
  }
  if old_name == new_name {
    return Ok(empty_result())
  }
  if table_index(table, new_name) is Some(_) {
    return Err({ message: "duplicate column: " + new_name, line: 1, column: 1 })
  }
  table.columns[index] = {
    name: new_name,
    data_type: table.columns[index].data_type,
    nullable: table.columns[index].nullable,
    unique: table.columns[index].unique,
    default_value: table.columns[index].default_value,
  }
  Ok(empty_result())
}

///|
fn Connection::insert_statement(
  self : Connection,
  name : String,
  selected_columns : Array[String]?,
  new_rows : Array[Array[Value]],
) -> Result[QueryResult, SqlError] {
  let table = match self.get_table(name) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  let indices : Array[Int] = []
  match selected_columns {
    None =>
      for index = 0; index < table.columns.length(); index = index + 1 {
        indices.push(index)
      }
    Some(columns) =>
      for column in columns {
        let index = match table_index(table, column) {
          Some(value) => value
          None =>
            return Err({
              message: "unknown column: " + column,
              line: 1,
              column: 1,
            })
        }
        for previous in indices {
          if previous == index {
            return Err({
              message: "duplicate INSERT column: " + column,
              line: 1,
              column: 1,
            })
          }
        }
        indices.push(index)
      }
  }
  // Prepare every row before mutating the tree. Omitted named columns become
  // NULL. This is statement-level atomicity, not a transaction: one invalid
  // row rejects the whole INSERT.
  let prepared : Array[Array[Value]] = []
  for raw in new_rows {
    if raw.length() != indices.length() {
      return Err({ message: "column count mismatch", line: 1, column: 1 })
    }
    let row : Array[Value] = []
    for column in table.columns {
      row.push(column.default_value.unwrap_or(Null))
    }
    for input_index, table_index_value in indices.iter2() {
      match
        coerce(raw[input_index], table.columns[table_index_value].data_type) {
        Some(value) => {
          if value == Null && !table.columns[table_index_value].nullable {
            return Err({
              message: "NOT NULL constraint failed: " +
              name +
              "." +
              table.columns[table_index_value].name,
              line: 1,
              column: 1,
            })
          }
          row[table_index_value] = value
        }
        None =>
          return Err({
            message: "type mismatch for " +
            table.columns[table_index_value].name,
            line: 1,
            column: 1,
          })
      }
    }
    for index, value in row.iter2() {
      if value == Null && !table.columns[index].nullable {
        return Err({
          message: "NOT NULL constraint failed: " +
          name +
          "." +
          table.columns[index].name,
          line: 1,
          column: 1,
        })
      }
    }
    prepared.push(row)
  }
  let prospective = table.rows.rows().map(fn(pair) { pair.1 })
  for row in prepared {
    prospective.push(row)
  }
  match validate_unique_rows(name, table.columns, prospective) {
    Ok(_) => ()
    Err(problem) => return Err(problem)
  }
  for row in prepared {
    ignore(table.rows.append(row))
  }
  Ok(empty_result())
}

///|
pub fn Connection::execute(
  self : Connection,
  sql : String,
) -> Result[QueryResult, SqlError] {
  if self.closed {
    return Err({ message: "connection is closed", line: 1, column: 1 })
  }
  match self.storage_error {
    Some(message) =>
      return Err({ message: "storage error: " + message, line: 1, column: 1 })
    None => ()
  }
  let statement = match parse(sql) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  let target = match statement {
    Insert(name, _)
    | InsertColumns(name, _, _)
    | AlterTableAddColumn(name, _)
    | AlterTableDropColumn(name, _)
    | AlterTableRename(name, _)
    | AlterTableRenameColumn(name, _, _)
    | Select(_, name, _, _, _, _)
    | Update(name, _, _)
    | Delete(name, _) => Some(name)
    _ => None
  }
  match target {
    Some(name) if !self.tables.contains(name) =>
      return Err({ message: "no such table: " + name, line: 1, column: 1 })
    _ => ()
  }
  let result = match statement {
    CreateTable(name, columns) =>
      self.create_table_statement(name, columns, false)
    CreateTableIfNotExists(name, columns) =>
      self.create_table_statement(name, columns, true)
    AlterTableAddColumn(name, column) =>
      self.alter_table_add_column_statement(name, column)
    AlterTableDropColumn(name, column) =>
      self.alter_table_drop_column_statement(name, column)
    AlterTableRename(name, new_name) =>
      self.alter_table_rename_statement(name, new_name)
    AlterTableRenameColumn(name, old_name, new_name) =>
      self.alter_table_rename_column_statement(name, old_name, new_name)
    Insert(name, new_rows) => self.insert_statement(name, None, new_rows)
    InsertColumns(name, columns, new_rows) =>
      self.insert_statement(name, Some(columns), new_rows)
    Select(projection, name, filter, order, limit, offset) => {
      let table = match self.get_table(name) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      match validate_filter(filter, table) {
        Err(problem) => return Err(problem)
        Ok(_) => ()
      }
      let indices : Array[Int] = []
      let columns : Array[String] = []
      let distinct = match projection {
        DistinctAllColumns | DistinctNamedColumns(_) => true
        _ => false
      }
      match projection {
        AllColumns | DistinctAllColumns =>
          for i = 0; i < table.columns.length(); i = i + 1 {
            indices.push(i)
            columns.push(table.columns[i].name)
          }
        NamedColumns(names) | DistinctNamedColumns(names) =>
          for item in names {
            match table_index(table, item.name) {
              Some(i) => {
                indices.push(i)
                columns.push(item.output_name.unwrap_or(item.name))
              }
              None =>
                return Err({
                  message: "unknown column: " + item.name,
                  line: 1,
                  column: 1,
                })
            }
          }
        CountAll
        | CountColumn(_)
        | SumColumn(_)
        | AvgColumn(_)
        | MinColumn(_)
        | MaxColumn(_)
        | AggregateColumns(_)
        | AliasedProjection(_, _) => ()
      }
      let order_indices : Array[Int] = []
      for spec in order {
        let mut alias_index : Int? = None
        let mut ambiguous = false
        for output_index, output_name in columns.iter2() {
          if output_name == spec.column {
            match alias_index {
              None => alias_index = Some(indices[output_index])
              Some(previous) if previous != indices[output_index] =>
                ambiguous = true
              _ => ()
            }
          }
        }
        if ambiguous {
          return Err({
            message: "ambiguous ORDER BY alias: " + spec.column,
            line: 1,
            column: 1,
          })
        }
        let resolved = match alias_index {
          Some(index) => Some(index)
          None => table_index(table, spec.column)
        }
        match resolved {
          Some(index) => order_indices.push(index)
          None =>
            return Err({
              message: "unknown ORDER BY column: " + spec.column,
              line: 1,
              column: 1,
            })
        }
      }
      let mut selected : Array[Array[Value]] = []
      for pair in table.rows.rows() {
        let (_, row) = pair
        match matches(filter, table, row) {
          Ok(true) => selected.push(row)
          Ok(false) => ()
          Err(problem) => return Err(problem)
        }
      }
      if is_scalar_aggregate(projection) {
        return scalar_aggregate_result(
          projection, table, selected, limit, offset,
        )
      }
      if order.length() > 0 {
        let decorated : Array[(Int, Array[Value])] = []
        for original_index, row in selected.iter2() {
          decorated.push((original_index, row))
        }
        decorated.sort_by(fn(left, right) {
          for index = 0; index < order.length(); index = index + 1 {
            let comparison = value_compare(
              left.1[order_indices[index]],
              right.1[order_indices[index]],
            )
            if comparison != 0 {
              return if order[index].descending {
                -comparison
              } else {
                comparison
              }
            }
          }
          left.0.compare(right.0)
        })
        selected = decorated.map(fn(pair) { pair.1 })
      }
      let projected_rows : Array[Array[Value]] = []
      let distinct_keys : Map[String, Unit] = Map([])
      for row in selected {
        let output_row : Array[Value] = []
        for index in indices {
          output_row.push(row[index])
        }
        let key = if distinct { distinct_row_key(output_row) } else { "" }
        if !distinct || !distinct_keys.contains(key) {
          projected_rows.push(output_row)
          if distinct {
            distinct_keys[key] = ()
          }
        }
      }
      let result_rows : Array[Array[Value]] = []
      let stop = match limit {
        Some(n) => offset + n
        None => projected_rows.length()
      }
      for i = offset; i < projected_rows.length() && i < stop; i = i + 1 {
        result_rows.push(projected_rows[i])
      }
      Ok({ columns, rows: result_rows })
    }
    Update(name, assignments, filter) => {
      let table = match self.get_table(name) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      match validate_filter(filter, table) {
        Err(problem) => return Err(problem)
        Ok(_) => ()
      }
      // Resolve and coerce all assignments before touching stored rows.
      let prepared : Array[(Int, Value)] = []
      for assignment in assignments {
        let (column, raw) = assignment
        let index = match table_index(table, column) {
          Some(index) => index
          None =>
            return Err({
              message: "unknown column: " + column,
              line: 1,
              column: 1,
            })
        }
        let value = match coerce(raw, table.columns[index].data_type) {
          Some(value) => value
          None =>
            return Err({
              message: "type mismatch for " + column,
              line: 1,
              column: 1,
            })
        }
        if value == Null && !table.columns[index].nullable {
          return Err({
            message: "NOT NULL constraint failed: " + name + "." + column,
            line: 1,
            column: 1,
          })
        }
        prepared.push((index, value))
      }
      // Copy matching rows and replace the tree only after every predicate
      // evaluation succeeds, so an error cannot expose a partial UPDATE.
      let replaced : Array[(Int64, Array[Value])] = []
      for pair in table.rows.rows() {
        let (key, original) = pair
        let row = original.copy()
        match matches(filter, table, row) {
          Ok(true) =>
            for assignment in prepared {
              row[assignment.0] = assignment.1
            }
          Ok(false) => ()
          Err(problem) => return Err(problem)
        }
        replaced.push((key, row))
      }
      match
        validate_unique_rows(
          name,
          table.columns,
          replaced.map(fn(pair) { pair.1 }),
        ) {
        Ok(_) => ()
        Err(problem) => return Err(problem)
      }
      table.rows.replace(replaced)
      Ok(empty_result())
    }
    Delete(name, filter) => {
      let table = match self.get_table(name) {
        Ok(value) => value
        Err(problem) => return Err(problem)
      }
      match validate_filter(filter, table) {
        Err(problem) => return Err(problem)
        Ok(_) => ()
      }
      let kept : Array[(Int64, Array[Value])] = []
      for pair in table.rows.rows() {
        let (_, row) = pair
        match matches(filter, table, row) {
          Ok(false) => kept.push(pair)
          Ok(true) => ()
          Err(problem) => return Err(problem)
        }
      }
      table.rows.replace(kept)
      Ok(empty_result())
    }
    DropTable(name) => {
      if !self.tables.contains(name) {
        return Err({ message: "no such table: " + name, line: 1, column: 1 })
      }
      self.tables.remove(name)
      Ok(empty_result())
    }
    DropTableIfExists(name) => {
      if self.tables.contains(name) {
        self.tables.remove(name)
      }
      Ok(empty_result())
    }
  }
  if result is Ok(_) {
    match statement {
      Select(_, _, _, _, _, _) => ()
      _ => self.dirty = true
    }
  }
  result
}

///|
pub fn Connection::table_names(self : Connection) -> Array[String] {
  let names = self.tables.keys().to_array()
  names.sort()
  names
}

///|
fn type_name(t : DataType) -> String {
  match t {
    IntegerType => "INTEGER"
    TextType => "TEXT"
    RealType => "REAL"
  }
}

///|
pub fn Connection::schema(self : Connection, name : String) -> String? {
  match self.tables.get(name) {
    None => None
    Some(table) => {
      let b = StringBuilder::new()
      b.write_string("CREATE TABLE " + name + " (")
      for i = 0; i < table.columns.length(); i = i + 1 {
        if i > 0 {
          b.write_string(", ")
        }
        b.write_string(format_column(table.columns[i]))
      }
      b.write_string(");")
      Some(b.to_string())
    }
  }
}

///|
/// Render the whole database as replayable SQL: CREATE TABLE per schema
/// followed by one INSERT per stored row, in row order.
pub fn Connection::dump(self : Connection) -> Result[String, SqlError] {
  let b = StringBuilder::new()
  for name in self.table_names() {
    b.write_string(
      match self.schema(name) {
        Some(sql) => sql
        None => continue
      },
    )
    b.write_char('\n')
    let result = match self.execute("SELECT * FROM " + name) {
      Ok(r) => r
      Err(e) => return Err(e)
    }
    for row in result.rows {
      b.write_string("INSERT INTO " + name + " VALUES (")
      for i = 0; i < row.length(); i = i + 1 {
        if i > 0 {
          b.write_string(", ")
        }
        b.write_string(dump_value(row[i]))
      }
      b.write_string(");\n")
    }
  }
  Ok(b.to_string())
}

///|
fn dump_value(v : Value) -> String {
  match v {
    Null => "NULL"
    Integer(n) => n.to_string()
    Real(x) => x.to_string()
    Text(s) => quote_sql_text(s)
  }
}

///|
/// Quote every apostrophe, not just the first occurrence. Parameter binding,
/// snapshots, and SQL dumps all share this encoder so text can never terminate
/// its literal early and become executable SQL.
fn quote_sql_text(value : String) -> String {
  let output = StringBuilder::new()
  output.write_char('\'')
  for character in value {
    output.write_char(character)
    if character == '\'' {
      output.write_char('\'')
    }
  }
  output.write_char('\'')
  output.to_string()
}

///|
fn format_query_results(results : Array[QueryResult]) -> String {
  let b = StringBuilder::new()
  for index, result in results.iter2() {
    if index > 0 {
      b.write_char('\n')
    }
    if result.columns.length() == 0 {
      b.write_string("OK")
    } else {
      b.write_string(result.columns.join(" | "))
      b.write_char('\n')
      for row in result.rows {
        b.write_string(row.map(fn(v) { v.to_sql() }).join(" | "))
        b.write_char('\n')
      }
    }
  }
  b.to_string().trim_end(chars="\n").to_owned()
}

///|
pub fn Connection::run_line(
  self : Connection,
  line : String,
) -> Result[String, SqlError] {
  let input = line.trim().to_owned()
  if input == ".help" {
    return Ok(
      ".tables\n.schema [TABLE]\n.read FILE.sql\n.ast SQL\n.plan SQL\n.stats\n.integrity\n.pages\n.recovery\n.save\n.dump\n.version\n.quit\n.exit",
    )
  }
  if input == ".version" {
    return Ok("moonsql " + version())
  }
  if input == ".dump" {
    return self.dump()
  }
  if input == ".save" {
    let memory = self.path == ":memory:"
    match self.flush() {
      Err(problem) => return Err(problem)
      Ok(_) =>
        return Ok(if memory { "nothing to save (:memory:)" } else { "saved" })
    }
  }
  if input == ".tables" {
    return Ok(self.table_names().join("\n"))
  }
  if input == ".stats" {
    let stats = self.stats()
    let out = StringBuilder::new()
    out.write_string(
      "tables=" +
      stats.tables.to_string() +
      " rows=" +
      stats.rows.to_string() +
      " estimated_pages=" +
      stats.estimated_pages.to_string(),
    )
    for table in stats.table_stats {
      out.write_string(
        "\n" +
        table.name +
        ": columns=" +
        table.columns.to_string() +
        " rows=" +
        table.rows.to_string() +
        " estimated_bytes=" +
        table.estimated_bytes.to_string(),
      )
    }
    return Ok(out.to_string())
  }
  if input == ".integrity" {
    let logical = self.integrity_check()
    let physical = self.verify_roundtrip()
    if logical.ok && physical.ok {
      return Ok(
        "ok (" + (logical.checks + physical.checks).to_string() + " checks)",
      )
    }
    return Err({
      message: (logical.messages + physical.messages).join("; "),
      line: 1,
      column: 1,
    })
  }
  if input == ".pages" {
    return match self.dump_pages() {
      Ok(output) => Ok(output.trim_end(chars="\n").to_owned())
      Err(message) => Err({ message, line: 1, column: 1 })
    }
  }
  if input == ".recovery" {
    return Ok(
      match self.recovery_source() {
        Some(source) => "recovered from " + source + "; flush required"
        None => "primary generation"
      },
    )
  }
  if input == ".quit" || input == ".exit" {
    return match self.close_checked() {
      Ok(_) => Ok("bye")
      Err(problem) => Err(problem)
    }
  }
  if input == ".schema" {
    let names = self.table_names()
    if names.length() == 0 {
      return Ok("(no tables)")
    }
    return Ok(
      names.map(fn(name) { self.schema(name).unwrap_or("") }).join("\n"),
    )
  }
  if input.length() >= 7 && input[:7] == ".schema" {
    let name = input[7:].to_owned().trim().to_owned()
    return match self.schema(name) {
      Some(sql) => Ok(sql)
      None => Err({ message: "no such table: " + name, line: 1, column: 1 })
    }
  }
  if input.length() >= 4 && input[:4] == ".ast" {
    return debug_ast(input[4:].to_owned().trim().to_owned())
  }
  if input.length() >= 5 && input[:5] == ".plan" {
    let sql = input[5:].to_owned().trim().to_owned()
    if sql.length() == 0 {
      return Err({ message: ".plan requires SQL", line: 1, column: 1 })
    }
    return explain(sql).map(render_plan)
  }
  if input.length() >= 5 && input[:5] == ".read" {
    let path = input[5:].to_owned().trim().to_owned()
    if path.length() == 0 {
      return Err({ message: ".read requires a SQL file", line: 1, column: 1 })
    }
    let source = @fs.read_file_to_string(path) catch {
      _ =>
        return Err({
          message: "unable to read SQL file: " + path,
          line: 1,
          column: 1,
        })
    }
    let results = match self.execute_batch(source) {
      Ok(value) => value
      Err(problem) => return Err(problem)
    }
    return Ok(format_query_results(results))
  }
  let results = match self.execute_batch(input) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  Ok(format_query_results(results))
}
