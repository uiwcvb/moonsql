///|
test "BETWEEN formats plans and compares numeric and text ranges" {
  let source = "select id from samples where score not between 1 and 2.5 order by id"
  assert_eq(
    format_sql(source).unwrap(),
    "SELECT id FROM samples WHERE score NOT BETWEEN 1 AND 2.5 ORDER BY id ASC",
  )
  assert_true(
    render_plan(explain(source).unwrap()).contains(
      "score NOT BETWEEN 1 AND 2.5",
    ),
  )
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE samples (id INTEGER, score REAL, label TEXT)")
    .unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO samples VALUES (1, 1, 'alpha'), (2, 2.5, 'moon'), (3, 3, 'zeta')",
    )
    .unwrap(),
  )
  assert_eq(db.execute(source).unwrap().rows, [[Integer(3L)]])
  assert_eq(
    db
    .execute(
      "SELECT id FROM samples WHERE label BETWEEN 'beta' AND 'zeta' ORDER BY id",
    )
    .unwrap().rows,
    [[Integer(2L)], [Integer(3L)]],
  )
}

///|
test "BETWEEN preserves SQL three-valued short-circuit semantics" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE one (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO one VALUES (1)").unwrap())
  assert_eq(
    db.execute("SELECT id FROM one WHERE 5 BETWEEN 10 AND NULL").unwrap().rows,
    [],
  )
  assert_eq(
    db.execute("SELECT id FROM one WHERE 5 NOT BETWEEN 10 AND NULL").unwrap().rows,
    [[Integer(1L)]],
  )
  assert_eq(
    db.execute("SELECT id FROM one WHERE 5 BETWEEN NULL AND 10").unwrap().rows,
    [],
  )
  assert_eq(
    db.execute("SELECT id FROM one WHERE 15 NOT BETWEEN NULL AND 10").unwrap().rows,
    [[Integer(1L)]],
  )
  assert_eq(
    db.execute("SELECT id FROM one WHERE 5 BETWEEN 1 AND NULL").unwrap().rows,
    [],
  )
}

///|
test "BETWEEN validates both bounds before scanning" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE things (id INTEGER, label TEXT)").unwrap())
  ignore(db.execute("INSERT INTO things VALUES (1, 'one')").unwrap())
  assert_true(
    db.execute("SELECT * FROM things WHERE id BETWEEN 1 AND 'two'") is Err(_),
  )
  assert_true(
    db.execute("SELECT * FROM things WHERE label BETWEEN 1 AND 2") is Err(_),
  )
  assert_true(parse("SELECT * FROM things WHERE id BETWEEN 1") is Err(_))
  assert_true(parse("SELECT * FROM things WHERE id BETWEEN AND 2") is Err(_))
  assert_true(parse("SELECT * FROM things WHERE id NOT BETWEEN 1") is Err(_))
}

///|
test "BETWEEN predicates apply to UPDATE and DELETE" {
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
    db
    .execute("UPDATE jobs SET state = 'ready' WHERE id BETWEEN 2 AND 3")
    .unwrap(),
  )
  ignore(db.execute("DELETE FROM jobs WHERE id NOT BETWEEN 2 AND 4").unwrap())
  assert_eq(db.execute("SELECT id,state FROM jobs ORDER BY id").unwrap().rows, [
    [Integer(2L), Text("ready")],
    [Integer(3L), Text("ready")],
    [Integer(4L), Text("new")],
  ])
}
