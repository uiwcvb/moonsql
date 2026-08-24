///|
test "prepared statement executes repeatedly without rescanning placeholders" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE users (id INTEGER, name TEXT);").unwrap())
  let insert = db.prepare("INSERT INTO users VALUES (?, ?);").unwrap()
  assert_eq(insert.parameter_count(), 2)
  assert_eq(insert.sql(), "INSERT INTO users VALUES (?, ?);")
  ignore(db.execute_prepared(insert, [Integer(1L), Text("Ada")]).unwrap())
  ignore(db.execute_prepared(insert, [Integer(2L), Text("O'Brien")]).unwrap())
  let rows = db.execute("SELECT * FROM users ORDER BY id;").unwrap().rows
  assert_eq(rows, [[Integer(1L), Text("Ada")], [Integer(2L), Text("O'Brien")]])
}

///|
test "prepared statement supports predicates and pagination" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE scores (id INTEGER, score REAL);").unwrap())
  ignore(
    db.execute("INSERT INTO scores VALUES (1, 7), (2, 8.5), (3, 9);").unwrap(),
  )
  let query = db
    .prepare(
      "SELECT id FROM scores WHERE score >= ? ORDER BY id LIMIT ? OFFSET ?;",
    )
    .unwrap()
  let result = db
    .execute_prepared(query, [Real(8.0), Integer(1L), Integer(1L)])
    .unwrap()
  assert_eq(result.rows, [[Integer(3L)]])
}

///|
test "prepared binding preserves quoted question marks and escapes text" {
  let statement = prepare("INSERT INTO notes VALUES ('?', ?);").unwrap()
  assert_eq(statement.parameter_count(), 1)
  assert_eq(
    statement.bind([Text("it's safe")]).unwrap(),
    "INSERT INTO notes VALUES ('?', 'it''s safe');",
  )
}

///|
test "prepare rejects identifier parameters and malformed SQL" {
  let identifier = prepare("SELECT * FROM ? WHERE id = ?;")
  assert_true(identifier is Err(_))
  inspect(
    identifier.unwrap_err().message,
    content="parameters can only bind values, not identifiers",
  )
  assert_true(prepare("SELECT FROM users WHERE id = ?;") is Err(_))
}

///|
test "prepared binding reports missing and unused parameter numbers" {
  let statement = prepare("SELECT * FROM users WHERE id = ?;").unwrap()
  inspect(
    statement.bind([]).unwrap_err().message,
    content="missing value for parameter 1",
  )
  inspect(
    statement.bind([Integer(1L), Integer(2L)]).unwrap_err().message,
    content="unused parameter 2",
  )
}

///|
test "connection prepare rejects a closed connection" {
  let db = open(":memory:")
  db.close()
  inspect(
    db.prepare("SELECT * FROM users;").unwrap_err().message,
    content="connection is closed",
  )
}
