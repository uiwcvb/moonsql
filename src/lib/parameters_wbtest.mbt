///|
test "parameter binding escapes text rather than executing it as SQL" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE notes (id INTEGER, body TEXT)").unwrap()
  let _ = db
    .execute_params("INSERT INTO notes VALUES (?, ?)", [
      Integer(1L),
      Text("x'); DROP TABLE notes; --"),
    ])
    .unwrap()
  let result = db
    .execute_params("SELECT body FROM notes WHERE id = ?", [Integer(1L)])
    .unwrap()
  assert_eq(result.rows, [[Text("x'); DROP TABLE notes; --")]])
  assert_eq(db.table_names(), ["notes"])
}

///|
test "parameters bind integer real text and null values" {
  let db = open(":memory:")
  let _ = db
    .execute("CREATE TABLE values_table (i INTEGER, r REAL, t TEXT)")
    .unwrap()
  let _ = db
    .execute_params("INSERT INTO values_table VALUES (?, ?, ?), (?, ?, ?)", [
      Integer(7L),
      Real(2.5),
      Text("it's safe"),
      Integer(8L),
      Integer(3L),
      Null,
    ])
    .unwrap()
  let rows = db.execute("SELECT * FROM values_table ORDER BY i").unwrap().rows
  assert_eq(rows, [
    [Integer(7L), Real(2.5), Text("it's safe")],
    [Integer(8L), Real(3.0), Null],
  ])
}

///|
test "question marks inside strings are not placeholders" {
  let bound = bind_params("INSERT INTO t VALUES ('why?', ?, 'it''s ?')", [
    Text("yes?"),
  ]).unwrap()
  assert_eq(bound, "INSERT INTO t VALUES ('why?', 'yes?', 'it''s ?')")
}

///|
test "parameter count errors are structured" {
  let missing = bind_params("SELECT * FROM t\nWHERE id = ?", []).unwrap_err()
  assert_eq(missing.message, "missing value for parameter 1")
  assert_eq(missing.line, 2)
  assert_eq(missing.column, 12)
  let unused = bind_params("SELECT * FROM t", [Integer(1L)]).unwrap_err()
  assert_eq(unused.message, "unused parameter 1")
}

///|
test "parameters work in update delete and pagination" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE tasks (id INTEGER, label TEXT)").unwrap()
  let _ = db
    .execute("INSERT INTO tasks VALUES (1,'a'),(2,'b'),(3,'c')")
    .unwrap()
  let _ = db
    .execute_params("UPDATE tasks SET label = ? WHERE id = ?", [
      Text("done"),
      Integer(2L),
    ])
    .unwrap()
  let selected = db
    .execute_params("SELECT id,label FROM tasks ORDER BY id LIMIT ? OFFSET ?", [
      Integer(1L),
      Integer(1L),
    ])
    .unwrap()
  assert_eq(selected.rows, [[Integer(2L), Text("done")]])
  let _ = db
    .execute_params("DELETE FROM tasks WHERE id = ?", [Integer(1L)])
    .unwrap()
  assert_eq(db.execute("SELECT * FROM tasks").unwrap().rows.length(), 2)
}

///|
test "parameters cannot be used as identifiers" {
  let db = open(":memory:")
  let result = db.execute_params("SELECT * FROM ?", [Text("users")])
  let problem = result.unwrap_err()
  assert_eq(problem.message, "parameters can only bind values, not identifiers")
  assert_eq(problem.line, 1)
  assert_eq(problem.column, 15)
}

///|
test "parameters cannot replace selected or assigned column names" {
  assert_true(bind_params("SELECT ? FROM users", [Text("name")]) is Err(_))
  assert_true(bind_params("UPDATE users SET ? = 1", [Text("name")]) is Err(_))
  assert_true(
    bind_params("UPDATE users SET name = 1, ? = 2", [Text("other")]) is Err(_),
  )
}
