///|
test "idempotent table DDL parses and formats deterministically" {
  assert_eq(
    format_sql("create table if not exists jobs (id integer, note text)"),
    Ok("CREATE TABLE IF NOT EXISTS jobs (id INTEGER, note TEXT)"),
  )
  assert_eq(
    format_sql("drop table if exists jobs"),
    Ok("DROP TABLE IF EXISTS jobs"),
  )
  assert_true(
    debug_ast("CREATE TABLE IF NOT EXISTS jobs (id INTEGER)")
    .unwrap()
    .contains("CreateTableIfNotExists"),
  )
}

///|
test "idempotent DDL preserves an existing schema and tolerates missing drop" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE IF NOT EXISTS jobs (id INTEGER, note TEXT)")
    .unwrap(),
  )
  ignore(
    db.execute("CREATE TABLE IF NOT EXISTS jobs (replacement REAL)").unwrap(),
  )
  assert_eq(
    db.schema("jobs"),
    Some("CREATE TABLE jobs (id INTEGER, note TEXT);"),
  )
  ignore(db.execute("DROP TABLE IF EXISTS missing").unwrap())
  ignore(db.execute("DROP TABLE IF EXISTS jobs").unwrap())
  ignore(db.execute("DROP TABLE IF EXISTS jobs").unwrap())
  assert_eq(db.table_names(), [])
}

///|
test "named INSERT reorders values and fills omitted columns with NULL" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE people (id INTEGER, name TEXT, score REAL)")
    .unwrap(),
  )
  ignore(
    db
    .execute("INSERT INTO people (name, id) VALUES ('Ada', 1), ('Bob', 2)")
    .unwrap(),
  )
  ignore(db.execute("INSERT INTO people (score, id) VALUES (8, 3)").unwrap())
  assert_eq(db.execute("SELECT * FROM people ORDER BY id").unwrap().rows, [
    [Integer(1L), Text("Ada"), Null],
    [Integer(2L), Text("Bob"), Null],
    [Integer(3L), Null, Real(8.0)],
  ])
  assert_eq(
    format_sql("INSERT INTO people (name,id) VALUES ('Ada',1)"),
    Ok("INSERT INTO people (name, id) VALUES ('Ada', 1)"),
  )
}

///|
test "named INSERT rejects invalid mappings before changing rows" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE people (id INTEGER, name TEXT)").unwrap())
  ignore(db.execute("INSERT INTO people VALUES (1, 'kept')").unwrap())
  assert_true(db.execute("INSERT INTO people (id, id) VALUES (2, 3)") is Err(_))
  assert_true(db.execute("INSERT INTO people (missing) VALUES (2)") is Err(_))
  assert_true(db.execute("INSERT INTO people (id) VALUES (2, 3)") is Err(_))
  assert_true(
    db.execute("INSERT INTO people (id) VALUES (2), ('bad')") is Err(_),
  )
  assert_eq(db.execute("SELECT * FROM people").unwrap().rows, [
    [Integer(1L), Text("kept")],
  ])
}

///|
test "idempotent migration batch can be rerun" {
  let db = open(":memory:")
  let migration = "CREATE TABLE IF NOT EXISTS config (name TEXT, value TEXT);" +
    "INSERT INTO config (value, name) VALUES ('dark', 'theme');"
  assert_true(db.execute_batch(migration) is Ok(_))
  assert_true(db.execute_batch(migration) is Ok(_))
  assert_eq(db.execute("SELECT * FROM config").unwrap().rows.length(), 2)
}

///|
test "named INSERT composes with prepared values and page snapshots" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE notes (id INTEGER, body TEXT, rank REAL)").unwrap(),
  )
  let insert = db.prepare("INSERT INTO notes (body, id) VALUES (?, ?)").unwrap()
  ignore(
    db.execute_prepared(insert, [Text("safe ' text"), Integer(4L)]).unwrap(),
  )
  let reopened = open_snapshot(db.snapshot().unwrap()).unwrap()
  assert_eq(reopened.execute("SELECT * FROM notes").unwrap().rows, [
    [Integer(4L), Text("safe ' text"), Null],
  ])
}
