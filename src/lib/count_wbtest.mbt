///|
test "COUNT star parses, formats, outlines and plans" {
  let sql = "select count(*) from events where score >= 2 limit 1"
  assert_eq(
    format_sql(sql).unwrap(),
    "SELECT COUNT(*) FROM events WHERE score >= 2 LIMIT 1",
  )
  assert_true(debug_ast(sql).unwrap().contains("projection: COUNT(*)"))
  let plan = render_plan(explain(sql).unwrap())
  assert_true(plan.contains("Project columns=COUNT(*)"))
  assert_true(plan.contains("Filter expression=score >= 2"))
}

///|
test "COUNT star evaluates WHERE with SQL NULL semantics" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE events (id INTEGER, score REAL)").unwrap())
  ignore(
    db
    .execute("INSERT INTO events VALUES (1, 1.5), (2, 2), (3, NULL), (4, 9)")
    .unwrap(),
  )
  assert_eq(db.execute("SELECT COUNT(*) FROM events").unwrap().rows, [
    [Integer(4L)],
  ])
  assert_eq(
    db.execute("SELECT COUNT(*) FROM events WHERE score >= 2").unwrap().rows,
    [[Integer(2L)]],
  )
  assert_eq(
    db.execute("SELECT COUNT(*) FROM events WHERE score IS NULL").unwrap().rows,
    [[Integer(1L)]],
  )
}

///|
test "COUNT star returns zero for an empty match" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE events (id INTEGER)").unwrap())
  assert_eq(db.execute("SELECT COUNT(*) FROM events").unwrap().rows, [
    [Integer(0L)],
  ])
  ignore(db.execute("INSERT INTO events VALUES (1), (2)").unwrap())
  assert_eq(
    db.execute("SELECT COUNT(*) FROM events WHERE id > 10").unwrap().rows,
    [[Integer(0L)]],
  )
}

///|
test "COUNT star applies LIMIT and OFFSET to the aggregate row" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE events (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO events VALUES (1), (2)").unwrap())
  assert_eq(db.execute("SELECT COUNT(*) FROM events LIMIT 0").unwrap().rows, [])
  assert_eq(db.execute("SELECT COUNT(*) FROM events OFFSET 1").unwrap().rows, [])
  assert_eq(
    db.execute("SELECT COUNT(*) FROM events LIMIT 1 OFFSET 0").unwrap().rows,
    [[Integer(2L)]],
  )
}

///|
test "COUNT star rejects unsupported aggregate shapes" {
  assert_true(parse("SELECT COUNT * FROM events") is Err(_))
  assert_true(parse("SELECT COUNT(id, score) FROM events") is Err(_))
  assert_true(parse("SELECT COUNT() FROM events") is Err(_))
  assert_true(parse("SELECT COUNT(* FROM events") is Err(_))
  assert_true(parse("SELECT COUNT(*) FROM events ORDER BY id") is Err(_))
}
