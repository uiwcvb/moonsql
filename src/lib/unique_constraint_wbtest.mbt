///|
test "UNIQUE parses and formats as column metadata" {
  let sql = format_sql(
    "create table accounts (id integer unique not null, email text default 'pending' unique)",
  ).unwrap()
  assert_eq(
    sql, "CREATE TABLE accounts (id INTEGER NOT NULL UNIQUE, email TEXT UNIQUE DEFAULT 'pending')",
  )
  assert_true(parse("CREATE TABLE bad (id INTEGER UNIQUE UNIQUE)") is Err(_))
}

///|
test "UNIQUE rejects existing and same-batch duplicates atomically" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE users (id INTEGER UNIQUE, email TEXT UNIQUE)")
    .unwrap(),
  )
  ignore(
    db.execute("INSERT INTO users VALUES (1, 'ada@example.test')").unwrap(),
  )
  let before = db.snapshot().unwrap()
  let existing = db
    .execute("INSERT INTO users VALUES (1, 'other@example.test')")
    .unwrap_err()
  assert_eq(existing.message, "UNIQUE constraint failed: users.id")
  assert_eq(db.snapshot().unwrap(), before)
  let batch = db
    .execute(
      "INSERT INTO users VALUES (2, 'same@example.test'), (3, 'same@example.test')",
    )
    .unwrap_err()
  assert_eq(batch.message, "UNIQUE constraint failed: users.email")
  assert_eq(db.snapshot().unwrap(), before)
}

///|
test "UNIQUE follows SQL NULL semantics" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE aliases (id INTEGER UNIQUE, name TEXT)").unwrap(),
  )
  ignore(
    db.execute("INSERT INTO aliases VALUES (NULL, 'a'), (NULL, 'b')").unwrap(),
  )
  assert_eq(db.execute("SELECT * FROM aliases ORDER BY name").unwrap().rows, [
    [Null, Text("a")],
    [Null, Text("b")],
  ])
}

///|
test "UPDATE validates the complete future table before replacement" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE users (id INTEGER UNIQUE, team TEXT)").unwrap(),
  )
  ignore(
    db.execute("INSERT INTO users VALUES (1, 'red'), (2, 'blue')").unwrap(),
  )
  let before = db.snapshot().unwrap()
  let problem = db.execute("UPDATE users SET id = 9").unwrap_err()
  assert_eq(problem.message, "UNIQUE constraint failed: users.id")
  assert_eq(db.snapshot().unwrap(), before)
  ignore(db.execute("UPDATE users SET id = 3 WHERE id = 2").unwrap())
  assert_eq(db.execute("SELECT id FROM users ORDER BY id").unwrap().rows, [
    [Integer(1L)],
    [Integer(3L)],
  ])
}

///|
test "ADD UNIQUE column backfill is atomic" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO jobs VALUES (1), (2)").unwrap())
  let before = db.snapshot().unwrap()
  let problem = db
    .execute("ALTER TABLE jobs ADD COLUMN state TEXT UNIQUE DEFAULT 'queued'")
    .unwrap_err()
  assert_eq(problem.message, "UNIQUE constraint failed: jobs.state")
  assert_eq(db.snapshot().unwrap(), before)
  ignore(
    db.execute("ALTER TABLE jobs ADD COLUMN external_id TEXT UNIQUE").unwrap(),
  )
  assert_eq(
    db.schema("jobs"),
    Some("CREATE TABLE jobs (id INTEGER, external_id TEXT UNIQUE);"),
  )
}

///|
test "UNIQUE survives snapshots and column rename" {
  let db = open(":memory:")
  ignore(
    db
    .execute(
      "CREATE TABLE users (id INTEGER NOT NULL UNIQUE, email TEXT UNIQUE)",
    )
    .unwrap(),
  )
  ignore(
    db.execute("INSERT INTO users VALUES (1, 'ada@example.test')").unwrap(),
  )
  let reopened = open_snapshot(db.snapshot().unwrap()).unwrap()
  assert_eq(
    reopened.schema("users"),
    Some("CREATE TABLE users (id INTEGER NOT NULL UNIQUE, email TEXT UNIQUE);"),
  )
  ignore(
    reopened
    .execute("ALTER TABLE users RENAME COLUMN email TO address")
    .unwrap(),
  )
  let problem = reopened
    .execute("INSERT INTO users VALUES (2, 'ada@example.test')")
    .unwrap_err()
  assert_eq(problem.message, "UNIQUE constraint failed: users.address")
}

///|
test "integrity check detects logical constraint violations" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE users (id INTEGER NOT NULL UNIQUE)").unwrap())
  let table = db.tables["users"]
  ignore(table.rows.append([Integer(1L)]))
  ignore(table.rows.append([Integer(1L)]))
  ignore(table.rows.append([Null]))
  let report = db.integrity_check()
  assert_false(report.ok)
  assert_true(report.messages.join("\n").contains("violates UNIQUE column id"))
  assert_true(report.messages.join("\n").contains("NULL at NOT NULL column id"))
}
