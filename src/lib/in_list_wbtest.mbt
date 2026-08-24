///|
test "IN and NOT IN format explain and compare numeric values" {
  let source = "select id from samples where score not in (1,2.5,4) order by id"
  assert_eq(
    format_sql(source).unwrap(),
    "SELECT id FROM samples WHERE score NOT IN (1, 2.5, 4) ORDER BY id ASC",
  )
  assert_true(
    render_plan(explain(source).unwrap()).contains("score NOT IN (1, 2.5, 4)"),
  )
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE samples (id INTEGER, score REAL)").unwrap())
  ignore(
    db
    .execute("INSERT INTO samples VALUES (1, 1), (2, 2.5), (3, 3), (4, 4.0)")
    .unwrap(),
  )
  assert_eq(db.execute(source).unwrap().rows, [[Integer(3L)]])
  assert_eq(
    db
    .execute("SELECT id FROM samples WHERE score IN (1, 2.5, 9) ORDER BY id")
    .unwrap().rows,
    [[Integer(1L)], [Integer(2L)]],
  )
}

///|
test "IN follows SQL three-valued NULL semantics" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE values_table (id INTEGER, label TEXT)").unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO values_table VALUES (1, 'one'), (2, 'two'), (3, NULL)",
    )
    .unwrap(),
  )
  assert_eq(
    db
    .execute("SELECT id FROM values_table WHERE id IN (1, NULL) ORDER BY id")
    .unwrap().rows,
    [[Integer(1L)]],
  )
  assert_eq(
    db.execute("SELECT id FROM values_table WHERE id NOT IN (1, NULL)").unwrap().rows,
    [],
  )
  assert_eq(
    db
    .execute("SELECT id FROM values_table WHERE label IN ('one', NULL)")
    .unwrap().rows,
    [[Integer(1L)]],
  )
  assert_eq(
    db.execute("SELECT id FROM values_table WHERE label IN (NULL)").unwrap().rows,
    [],
  )
}

///|
test "IN validates all candidates before scanning" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE things (id INTEGER, label TEXT)").unwrap())
  ignore(db.execute("INSERT INTO things VALUES (1, 'one')").unwrap())
  assert_true(
    db.execute("SELECT * FROM things WHERE id IN (1, 'one')") is Err(_),
  )
  assert_true(
    db.execute("SELECT * FROM things WHERE label IN ('one', 2)") is Err(_),
  )
  assert_true(parse("SELECT * FROM things WHERE id IN ()") is Err(_))
  assert_true(parse("SELECT * FROM things WHERE id IN (1,)") is Err(_))
  assert_true(parse("SELECT * FROM things WHERE id NOT 1") is Err(_))
}

///|
test "IN predicates apply to UPDATE and DELETE" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER, state TEXT)").unwrap())
  ignore(
    db
    .execute(
      "INSERT INTO jobs VALUES (1, 'new'), (2, 'new'), (3, 'new'), (4, 'new')",
    )
    .unwrap(),
  )
  ignore(
    db.execute("UPDATE jobs SET state = 'ready' WHERE id IN (1, 3)").unwrap(),
  )
  ignore(db.execute("DELETE FROM jobs WHERE id NOT IN (1, 2, 3)").unwrap())
  assert_eq(db.execute("SELECT state FROM jobs ORDER BY id").unwrap().rows, [
    [Text("ready")],
    [Text("new")],
    [Text("ready")],
  ])
}
