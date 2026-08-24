///|
/// A reusable positional-parameter binding plan. Preparing validates legal
/// placeholder positions and SQL syntax once; binding then joins pre-scanned
/// segments without walking quotes and keywords again.
pub struct PreparedStatement {
  priv source : String
  priv segments : Array[String]
  priv positions : Array[(Int, Int)]
  priv end_line : Int
  priv end_column : Int
}

///|
fn parameter_plan(sql : String) -> Result[PreparedStatement, SqlError] {
  let chars = sql.to_array()
  let segments : Array[String] = []
  let positions : Array[(Int, Int)] = []
  let mut part = StringBuilder::new()
  let mut i = 0
  let mut line = 1
  let mut column = 1
  let mut quoted = false
  let mut statement = ""
  let mut clause = ""
  let mut last_symbol = ""
  while i < chars.length() {
    let ch = chars[i]
    if ch == '\'' {
      part.write_char(ch)
      if quoted && i + 1 < chars.length() && chars[i + 1] == '\'' {
        part.write_char('\'')
        i = i + 2
        column = column + 2
        continue
      }
      quoted = !quoted
      if !quoted {
        last_symbol = "literal"
      }
      i = i + 1
      column = column + 1
      continue
    }
    if !quoted && (ch.is_ascii_alphabetic() || ch == '_') {
      let word = StringBuilder::new()
      while i < chars.length() &&
            (
              chars[i].is_ascii_alphabetic() ||
              chars[i].is_ascii_digit() ||
              chars[i] == '_'
            ) {
        word.write_char(chars[i])
        part.write_char(chars[i])
        i = i + 1
        column = column + 1
      }
      let upper = word.to_string().to_upper()
      if statement == "" {
        statement = upper
      }
      match upper {
        "VALUES"
        | "SET"
        | "WHERE"
        | "LIMIT"
        | "OFFSET"
        | "ORDER"
        | "FROM"
        | "INTO"
        | "TABLE" => clause = upper
        _ => ()
      }
      last_symbol = "word"
      continue
    }
    if ch == '?' && !quoted {
      let value_position = clause == "VALUES" ||
        clause == "WHERE" ||
        clause == "LIMIT" ||
        clause == "OFFSET" ||
        (statement == "UPDATE" && clause == "SET" && last_symbol == "=")
      if !value_position {
        return Err({
          message: "parameters can only bind values, not identifiers",
          line,
          column,
        })
      }
      segments.push(part.to_string())
      positions.push((line, column))
      part = StringBuilder::new()
      last_symbol = "parameter"
    } else {
      part.write_char(ch)
      if !quoted && ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n' {
        last_symbol = ch.to_string()
      }
    }
    if ch == '\n' {
      line = line + 1
      column = 1
    } else {
      column = column + 1
    }
    i = i + 1
  }
  segments.push(part.to_string())
  Ok({ source: sql, segments, positions, end_line: line, end_column: column })
}

///|
/// Return the number of positional values required by this statement.
pub fn PreparedStatement::parameter_count(self : PreparedStatement) -> Int {
  self.positions.length()
}

///|
/// Return the original SQL text used to prepare the binding plan.
pub fn PreparedStatement::sql(self : PreparedStatement) -> String {
  self.source
}

///|
/// Bind typed values to a pre-scanned statement. Text is escaped with SQL's
/// doubled-quote rule and placeholders inside quoted strings remain literal.
pub fn PreparedStatement::bind(
  self : PreparedStatement,
  params : Array[Value],
) -> Result[String, SqlError] {
  if params.length() < self.positions.length() {
    let location = self.positions[params.length()]
    return Err({
      message: "missing value for parameter " +
      (params.length() + 1).to_string(),
      line: location.0,
      column: location.1,
    })
  }
  if params.length() > self.positions.length() {
    return Err({
      message: "unused parameter " + (self.positions.length() + 1).to_string(),
      line: self.end_line,
      column: self.end_column,
    })
  }
  let output = StringBuilder::new()
  for index = 0; index < self.positions.length(); index = index + 1 {
    output.write_string(self.segments[index])
    output.write_string(dump_value(params[index]))
  }
  output.write_string(self.segments[self.segments.length() - 1])
  Ok(output.to_string())
}

///|
/// Prepare a reusable positional binding plan and validate the resulting SQL
/// shape with neutral integer probe values. Schema/type checks still occur at
/// execution because they depend on the target connection.
pub fn prepare(sql : String) -> Result[PreparedStatement, SqlError] {
  let statement = match parameter_plan(sql) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  let probes : Array[Value] = []
  for index = 0; index < statement.parameter_count(); index = index + 1 {
    probes.push(Integer(0L))
  }
  let bound = match statement.bind(probes) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  match parse(bound) {
    Ok(_) => Ok(statement)
    Err(problem) => Err(problem)
  }
}

///|
/// Bind positional `?` parameters as SQL literals. Use `prepare` when the same
/// SQL shape will execute repeatedly.
pub fn bind_params(
  sql : String,
  params : Array[Value],
) -> Result[String, SqlError] {
  match parameter_plan(sql) {
    Ok(statement) => statement.bind(params)
    Err(problem) => Err(problem)
  }
}

///|
/// Prepare through a connection so closed/storage-error state is rejected at
/// the same boundary as execution.
pub fn Connection::prepare(
  self : Connection,
  sql : String,
) -> Result[PreparedStatement, SqlError] {
  if self.closed {
    return Err({ message: "connection is closed", line: 1, column: 1 })
  }
  match self.storage_error {
    Some(message) =>
      return Err({ message: "storage error: " + message, line: 1, column: 1 })
    None => ()
  }
  prepare(sql)
}

///|
/// Execute a prepared binding plan with typed positional values.
pub fn Connection::execute_prepared(
  self : Connection,
  statement : PreparedStatement,
  params : Array[Value],
) -> Result[QueryResult, SqlError] {
  let bound = match statement.bind(params) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  self.execute(bound)
}

///|
/// Execute SQL with positional value parameters. Values are encoded as typed
/// SQL literals before parsing; callers never need to quote or escape them.
pub fn Connection::execute_params(
  self : Connection,
  sql : String,
  params : Array[Value],
) -> Result[QueryResult, SqlError] {
  let bound = match bind_params(sql, params) {
    Ok(value) => value
    Err(problem) => return Err(problem)
  }
  self.execute(bound)
}
