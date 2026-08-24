///|
test "ALTER TABLE rename forms parse format and explain" {
  assert_eq(
    format_sql("alter table jobs rename to tasks").unwrap(),
    "ALTER TABLE jobs RENAME TO tasks",
  )
  assert_eq(
    format_sql("alter table tasks rename column title to summary").unwrap(),
    "ALTER TABLE tasks RENAME COLUMN title TO summary",
  )
  assert_true(
    debug_ast("ALTER TABLE jobs RENAME TO tasks")
    .unwrap()
    .contains("AlterTableRename"),
  )
  assert_true(
    render_plan(
      explain("ALTER TABLE tasks RENAME COLUMN title TO summary").unwrap(),
    ).contains("RenameColumn table=tasks column=title to=summary"),
  )
}

///|
test "table rename preserves rows schema and subsequent mutations" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER, title TEXT)").unwrap())
  ignore(db.execute("INSERT INTO jobs VALUES (1, 'build')").unwrap())
  ignore(db.execute("ALTER TABLE jobs RENAME TO tasks").unwrap())
  assert_eq(db.table_names(), ["tasks"])
  assert_eq(
    db.schema("tasks"),
    Some("CREATE TABLE tasks (id INTEGER, title TEXT);"),
  )
  assert_true(db.execute("SELECT * FROM jobs") is Err(_))
  ignore(db.execute("INSERT INTO tasks VALUES (2, 'test')").unwrap())
  assert_eq(db.execute("SELECT * FROM tasks ORDER BY id").unwrap().rows, [
    [Integer(1L), Text("build")],
    [Integer(2L), Text("test")],
  ])
}

///|
test "column rename preserves values and updates query resolution" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE tasks (id INTEGER, title TEXT)").unwrap())
  ignore(db.execute("INSERT INTO tasks VALUES (1, 'build')").unwrap())
  ignore(
    db.execute("ALTER TABLE tasks RENAME COLUMN title TO summary").unwrap(),
  )
  assert_eq(
    db.schema("tasks"),
    Some("CREATE TABLE tasks (id INTEGER, summary TEXT);"),
  )
  assert_true(db.execute("SELECT title FROM tasks") is Err(_))
  assert_eq(db.execute("SELECT summary FROM tasks").unwrap().rows, [
    [Text("build")],
  ])
  ignore(db.execute("UPDATE tasks SET summary = 'done' WHERE id = 1").unwrap())
  assert_eq(db.execute("SELECT summary FROM tasks").unwrap().rows, [
    [Text("done")],
  ])
}

///|
test "rename collisions fail without changing the snapshot" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE left_table (id INTEGER, note TEXT)").unwrap())
  ignore(db.execute("CREATE TABLE right_table (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO left_table VALUES (1, 'kept')").unwrap())
  let before = db.snapshot().unwrap()
  assert_true(
    db.execute("ALTER TABLE left_table RENAME TO right_table") is Err(_),
  )
  assert_eq(db.snapshot().unwrap(), before)
  assert_true(
    db.execute("ALTER TABLE left_table RENAME COLUMN note TO id") is Err(_),
  )
  assert_eq(db.snapshot().unwrap(), before)
}

///|
test "rename validates missing objects and malformed syntax" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER)").unwrap())
  assert_true(db.execute("ALTER TABLE missing RENAME TO tasks") is Err(_))
  assert_true(
    db.execute("ALTER TABLE jobs RENAME COLUMN missing TO value") is Err(_),
  )
  assert_true(parse("ALTER TABLE jobs RENAME tasks") is Err(_))
  assert_true(parse("ALTER TABLE jobs RENAME COLUMN id value") is Err(_))
}

///|
test "renamed table and column survive portable page snapshots" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER, title TEXT)").unwrap())
  ignore(db.execute("INSERT INTO jobs VALUES (1, 'build')").unwrap())
  ignore(db.execute("ALTER TABLE jobs RENAME COLUMN title TO summary").unwrap())
  ignore(db.execute("ALTER TABLE jobs RENAME TO tasks").unwrap())
  let reopened = open_snapshot(db.snapshot().unwrap()).unwrap()
  assert_eq(reopened.table_names(), ["tasks"])
  assert_eq(reopened.execute("SELECT id,summary FROM tasks").unwrap().rows, [
    [Integer(1L), Text("build")],
  ])
}
