///|
test "IS NULL and IS NOT NULL select stored nulls" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE items (id INTEGER, note TEXT);").unwrap())
  ignore(
    db
    .execute("INSERT INTO items VALUES (1, NULL), (2, 'x'), (3, NULL);")
    .unwrap(),
  )
  let nulls = db
    .execute("SELECT id FROM items WHERE note IS NULL ORDER BY id;")
    .unwrap()
  assert_eq(nulls.rows, [[Integer(1L)], [Integer(3L)]])
  let present = db
    .execute("SELECT id FROM items WHERE note IS NOT NULL ORDER BY id;")
    .unwrap()
  assert_eq(present.rows, [[Integer(2L)]])
}

///|
test "NULL predicates compose with NOT AND and OR" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE flags (id INTEGER, value REAL);").unwrap())
  ignore(
    db.execute("INSERT INTO flags VALUES (1, NULL), (2, 2), (3, 3);").unwrap(),
  )
  assert_eq(
    db
    .execute("SELECT id FROM flags WHERE NOT value IS NULL ORDER BY id;")
    .unwrap().rows,
    [[Integer(2L)], [Integer(3L)]],
  )
  assert_eq(
    db
    .execute("SELECT id FROM flags WHERE value IS NULL OR id = 3 ORDER BY id;")
    .unwrap().rows,
    [[Integer(1L)], [Integer(3L)]],
  )
  assert_eq(
    db
    .execute("SELECT id FROM flags WHERE value IS NOT NULL AND id > 2;")
    .unwrap().rows,
    [[Integer(3L)]],
  )
}

///|
test "UPDATE and DELETE accept NULL predicates" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE tasks (id INTEGER, state TEXT);").unwrap())
  ignore(
    db
    .execute("INSERT INTO tasks VALUES (1, NULL), (2, 'done'), (3, NULL);")
    .unwrap(),
  )
  ignore(
    db.execute("UPDATE tasks SET state='todo' WHERE state IS NULL;").unwrap(),
  )
  assert_eq(
    db.execute("SELECT id FROM tasks WHERE state IS NULL;").unwrap().rows.length(),
    0,
  )
  ignore(
    db
    .execute("DELETE FROM tasks WHERE state IS NOT NULL AND id <> 2;")
    .unwrap(),
  )
  assert_eq(db.execute("SELECT id FROM tasks ORDER BY id;").unwrap().rows, [
    [Integer(2L)],
  ])
}

///|
test "NULL predicate formatting and plans are canonical" {
  assert_eq(
    format_sql("select id from t where value is not null").unwrap(),
    "SELECT id FROM t WHERE value IS NOT NULL",
  )
  let plan = explain("SELECT * FROM t WHERE value IS NULL;").unwrap()
  assert_true(render_plan(plan).contains("value IS NULL"))
}

///|
test "IS predicates require a literal NULL keyword" {
  for
    sql in [
      "SELECT * FROM t WHERE value IS;", "SELECT * FROM t WHERE value IS 1;", "SELECT * FROM t WHERE value IS NOT 1;",
    ] {
    let problem = parse(sql).unwrap_err()
    assert_eq(problem.message, "expected NULL after IS or IS NOT")
    assert_true(problem.column > 1)
  }
}

///|
test "ordinary equality with NULL remains SQL unknown" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE nullable (id INTEGER, value TEXT);").unwrap())
  ignore(db.execute("INSERT INTO nullable VALUES (1, NULL);").unwrap())
  assert_eq(
    db.execute("SELECT * FROM nullable WHERE value = NULL;").unwrap().rows.length(),
    0,
  )
  assert_eq(
    db.execute("SELECT * FROM nullable WHERE value IS NULL;").unwrap().rows.length(),
    1,
  )
}
