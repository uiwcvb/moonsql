///|
test "ALTER TABLE DROP COLUMN parses formats and explains" {
  assert_eq(
    format_sql("alter table jobs drop title").unwrap(),
    "ALTER TABLE jobs DROP COLUMN title",
  )
  assert_true(
    debug_ast("ALTER TABLE jobs DROP COLUMN title")
    .unwrap()
    .contains("AlterTableDropColumn"),
  )
  assert_true(
    render_plan(explain("ALTER TABLE jobs DROP COLUMN title").unwrap()).contains(
      "AlterTable table=jobs drop=title",
    ),
  )
}

///|
test "DROP COLUMN removes schema and values but preserves row order" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE jobs (id INTEGER, title TEXT, score REAL)")
    .unwrap(),
  )
  ignore(
    db
    .execute("INSERT INTO jobs VALUES (1, 'build', 9.5), (2, 'test', 8.0)")
    .unwrap(),
  )
  ignore(db.execute("ALTER TABLE jobs DROP COLUMN title").unwrap())
  assert_eq(
    db.schema("jobs"),
    Some("CREATE TABLE jobs (id INTEGER, score REAL);"),
  )
  assert_eq(db.execute("SELECT * FROM jobs ORDER BY id").unwrap().rows, [
    [Integer(1L), Real(9.5)],
    [Integer(2L), Real(8.0)],
  ])
  assert_true(db.execute("SELECT title FROM jobs") is Err(_))
}

///|
test "DROP COLUMN rejects the only column without mutation" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE singleton (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO singleton VALUES (7)").unwrap())
  let before = db.snapshot().unwrap()
  let problem = db.execute("ALTER TABLE singleton DROP COLUMN id").unwrap_err()
  assert_true(problem.message.contains("only column"))
  assert_eq(db.snapshot().unwrap(), before)
}

///|
test "DROP COLUMN rejects unknown tables columns and trailing input" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER, title TEXT)").unwrap())
  let before = db.snapshot().unwrap()
  assert_true(db.execute("ALTER TABLE missing DROP COLUMN title") is Err(_))
  assert_true(db.execute("ALTER TABLE jobs DROP COLUMN missing") is Err(_))
  assert_true(parse("ALTER TABLE jobs DROP COLUMN") is Err(_))
  assert_true(parse("ALTER TABLE jobs DROP COLUMN title extra") is Err(_))
  assert_eq(db.snapshot().unwrap(), before)
}

///|
test "DROP COLUMN composes with add rename insert and update" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER, stale TEXT)").unwrap())
  ignore(db.execute("INSERT INTO jobs VALUES (1, 'remove')").unwrap())
  ignore(db.execute("ALTER TABLE jobs ADD COLUMN status TEXT").unwrap())
  ignore(db.execute("ALTER TABLE jobs DROP COLUMN stale").unwrap())
  ignore(db.execute("ALTER TABLE jobs RENAME COLUMN status TO state").unwrap())
  ignore(db.execute("ALTER TABLE jobs RENAME TO tasks").unwrap())
  ignore(db.execute("UPDATE tasks SET state = 'done' WHERE id = 1").unwrap())
  ignore(db.execute("INSERT INTO tasks VALUES (2, 'queued')").unwrap())
  assert_eq(db.execute("SELECT * FROM tasks ORDER BY id").unwrap().rows, [
    [Integer(1L), Text("done")],
    [Integer(2L), Text("queued")],
  ])
}

///|
test "dropped columns remain absent after portable snapshot reopen" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE jobs (id INTEGER, stale TEXT, title TEXT)")
    .unwrap(),
  )
  ignore(db.execute("INSERT INTO jobs VALUES (1, 'remove', 'kept')").unwrap())
  ignore(db.execute("ALTER TABLE jobs DROP COLUMN stale").unwrap())
  let reopened = open_snapshot(db.snapshot().unwrap()).unwrap()
  assert_eq(reopened.execute("SELECT * FROM jobs").unwrap().rows, [
    [Integer(1L), Text("kept")],
  ])
  assert_eq(
    reopened.schema("jobs"),
    Some("CREATE TABLE jobs (id INTEGER, title TEXT);"),
  )
}
