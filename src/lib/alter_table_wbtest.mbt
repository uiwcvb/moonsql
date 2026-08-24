///|
test "ALTER TABLE ADD COLUMN parses formats and explains" {
  assert_eq(
    format_sql("alter table users add column score real").unwrap(),
    "ALTER TABLE users ADD COLUMN score REAL",
  )
  assert_eq(
    format_sql("ALTER TABLE users ADD note TEXT").unwrap(),
    "ALTER TABLE users ADD COLUMN note TEXT",
  )
  assert_true(
    debug_ast("ALTER TABLE users ADD COLUMN score REAL")
    .unwrap()
    .contains("AlterTableAddColumn"),
  )
  assert_true(
    render_plan(explain("ALTER TABLE users ADD score REAL").unwrap()).contains(
      "AlterTable table=users add=score",
    ),
  )
}

///|
test "ALTER TABLE ADD COLUMN backfills existing rows with NULL" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE users (id INTEGER, name TEXT)").unwrap())
  ignore(db.execute("INSERT INTO users VALUES (1, 'Ada'), (2, 'Bob')").unwrap())
  ignore(db.execute("ALTER TABLE users ADD COLUMN score REAL").unwrap())
  assert_eq(
    db.schema("users"),
    Some("CREATE TABLE users (id INTEGER, name TEXT, score REAL);"),
  )
  assert_eq(db.execute("SELECT * FROM users ORDER BY id").unwrap().rows, [
    [Integer(1L), Text("Ada"), Null],
    [Integer(2L), Text("Bob"), Null],
  ])
  ignore(db.execute("INSERT INTO users VALUES (3, 'Cyd', 9.5)").unwrap())
  assert_eq(db.execute("SELECT score FROM users WHERE id = 3").unwrap().rows, [
    [Real(9.5)],
  ])
}

///|
test "ALTER TABLE rejects duplicate columns without changing data" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE users (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO users VALUES (7)").unwrap())
  let before = db.snapshot().unwrap()
  let problem = db.execute("ALTER TABLE users ADD COLUMN id TEXT")
  assert_true(problem is Err(_))
  assert_eq(db.snapshot().unwrap(), before)
  assert_eq(db.schema("users"), Some("CREATE TABLE users (id INTEGER);"))
  assert_eq(db.execute("SELECT * FROM users").unwrap().rows, [[Integer(7L)]])
}

///|
test "ALTER TABLE validates syntax and missing tables" {
  assert_true(parse("ALTER users ADD score REAL") is Err(_))
  assert_true(parse("ALTER TABLE users score REAL") is Err(_))
  assert_true(parse("ALTER TABLE users ADD score BLOB") is Err(_))
  let db = open(":memory:")
  assert_true(db.execute("ALTER TABLE missing ADD score REAL") is Err(_))
}

///|
test "ALTER TABLE schema evolution survives page snapshots" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE events (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO events VALUES (1)").unwrap())
  ignore(db.execute("ALTER TABLE events ADD COLUMN label TEXT").unwrap())
  ignore(db.execute("INSERT INTO events VALUES (2, 'ready')").unwrap())
  let reopened = open_snapshot(db.snapshot().unwrap()).unwrap()
  assert_eq(
    reopened.execute("SELECT * FROM events ORDER BY id").unwrap().rows,
    [[Integer(1L), Null], [Integer(2L), Text("ready")]],
  )
}
