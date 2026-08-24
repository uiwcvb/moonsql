///|
priv struct SqlChunk {
  text : String
  line : Int
  column : Int
}

///|
fn chunk_has_sql(text : String) -> Bool {
  match lex(text) {
    Ok(tokens) => tokens.length() > 1
    Err(_) => true
  }
}

///|
/// Split a SQL script on semicolons outside strings and `--` line comments,
/// retaining source origins for batch diagnostics.
fn sql_chunks(source : String) -> Array[SqlChunk] {
  let chars = source.to_array()
  let chunks : Array[SqlChunk] = []
  let mut output = StringBuilder::new()
  let mut start_line = 1
  let mut start_column = 1
  let mut line = 1
  let mut column = 1
  let mut quoted = false
  let mut comment = false
  let mut index = 0
  while index < chars.length() {
    let character = chars[index]
    if comment {
      output.write_char(character)
      if character == '\n' {
        comment = false
        line = line + 1
        column = 1
      } else {
        column = column + 1
      }
      index = index + 1
      continue
    }
    if !quoted &&
      character == '-' &&
      index + 1 < chars.length() &&
      chars[index + 1] == '-' {
      output.write_string("--")
      comment = true
      index = index + 2
      column = column + 2
      continue
    }
    if character == '\'' {
      output.write_char(character)
      if quoted && index + 1 < chars.length() && chars[index + 1] == '\'' {
        output.write_char('\'')
        index = index + 2
        column = column + 2
        continue
      }
      quoted = !quoted
      index = index + 1
      column = column + 1
      continue
    }
    if character == ';' && !quoted {
      output.write_char(character)
      let text = output.to_string()
      if chunk_has_sql(text) {
        chunks.push({ text, line: start_line, column: start_column })
      }
      output = StringBuilder::new()
      start_line = line
      start_column = column + 1
      index = index + 1
      column = column + 1
      continue
    }
    output.write_char(character)
    if character == '\n' {
      line = line + 1
      column = 1
    } else {
      column = column + 1
    }
    index = index + 1
  }
  let tail = output.to_string()
  if chunk_has_sql(tail) {
    chunks.push({ text: tail, line: start_line, column: start_column })
  }
  chunks
}

///|
/// Return executable statements from a script. Empty/comment-only chunks are
/// omitted and original spelling/comments are preserved.
pub fn split_sql_statements(source : String) -> Array[String] {
  sql_chunks(source).map(fn(chunk) { chunk.text })
}

///|
fn batch_problem(problem : SqlError, chunk : SqlChunk, index : Int) -> SqlError {
  {
    message: "batch statement " +
    (index + 1).to_string() +
    ": " +
    problem.message,
    line: chunk.line + problem.line - 1,
    column: if problem.line == 1 {
      chunk.column + problem.column - 1
    } else {
      problem.column
    },
  }
}

///|
/// Execute a migration/script batch in order and return every statement result.
/// This is deliberately not a transaction: successful earlier statements remain
/// applied if a later statement fails.
pub fn Connection::execute_batch(
  self : Connection,
  source : String,
) -> Result[Array[QueryResult], SqlError] {
  let results : Array[QueryResult] = []
  let chunks = sql_chunks(source)
  for index, chunk in chunks.iter2() {
    match self.execute(chunk.text) {
      Ok(result) => results.push(result)
      Err(problem) =>
        return Err(
          if chunks.length() == 1 {
            problem
          } else {
            batch_problem(problem, chunk, index)
          },
        )
    }
  }
  Ok(results)
}

///|
/// True when the buffer ends after a semicolon, allowing only whitespace or
/// `--` comments afterward. Semicolons in strings/comments do not finish input.
pub fn sql_ready(sql : String) -> Bool {
  let chars = sql.to_array()
  let mut quoted = false
  let mut comment = false
  let mut ready = false
  let mut index = 0
  while index < chars.length() {
    let character = chars[index]
    if comment {
      if character == '\n' {
        comment = false
      }
      index = index + 1
      continue
    }
    if !quoted &&
      character == '-' &&
      index + 1 < chars.length() &&
      chars[index + 1] == '-' {
      comment = true
      index = index + 2
      continue
    }
    if character == '\'' {
      if quoted && index + 1 < chars.length() && chars[index + 1] == '\'' {
        index = index + 2
        continue
      }
      quoted = !quoted
      ready = false
      index = index + 1
      continue
    }
    if !quoted && character == ';' {
      ready = true
    } else if !character.is_whitespace() {
      ready = false
    }
    index = index + 1
  }
  ready && !quoted
}
