///|
test "DISTINCT parses, formats, outlines and plans" {
  let sql = "select distinct state from jobs where id > 0 order by state"
  assert_eq(
    format_sql(sql).unwrap(),
    "SELECT DISTINCT state FROM jobs WHERE id > 0 ORDER BY state ASC",
  )
  assert_true(debug_ast(sql).unwrap().contains("projection: DISTINCT state"))
  let plan = render_plan(explain(sql).unwrap())
  assert_true(plan.contains("Project columns=DISTINCT state"))
  assert_true(plan.contains("Sort column=state direction=ASC"))
}

///|
test "DISTINCT named projection removes duplicate rows" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER, state TEXT)").unwrap())
  ignore(
    db
    .execute(
      "INSERT INTO jobs VALUES (1, 'ready'), (2, 'done'), (3, 'ready'), (4, 'done')",
    )
    .unwrap(),
  )
  let result = db
    .execute("SELECT DISTINCT state FROM jobs ORDER BY state")
    .unwrap()
  assert_eq(result.columns, ["state"])
  assert_eq(result.rows, [[Text("done")], [Text("ready")]])
}

///|
test "DISTINCT applies after projection and treats NULL values as one row" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE samples (group_id INTEGER, note TEXT)").unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO samples VALUES (1, NULL), (2, NULL), (3, 'x'), (4, 'x')",
    )
    .unwrap(),
  )
  assert_eq(
    db.execute("SELECT DISTINCT note FROM samples ORDER BY note").unwrap().rows,
    [[Null], [Text("x")]],
  )
}

///|
test "DISTINCT star compares complete rows" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE pairs (left_value INTEGER, right_value TEXT)")
    .unwrap(),
  )
  ignore(
    db.execute("INSERT INTO pairs VALUES (1, 'a'), (1, 'a'), (1, 'b')").unwrap(),
  )
  assert_eq(db.execute("SELECT DISTINCT * FROM pairs").unwrap().rows, [
    [Integer(1L), Text("a")],
    [Integer(1L), Text("b")],
  ])
  ignore(
    db
    .execute("CREATE TABLE tricky (left_value TEXT, right_value TEXT)")
    .unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO tricky VALUES ('a', 'b;c'), ('a;b', 'c'), ('a', 'b;c'), ('', 'a;b')",
    )
    .unwrap(),
  )
  assert_eq(db.execute("SELECT DISTINCT * FROM tricky").unwrap().rows, [
    [Text("a"), Text("b;c")],
    [Text("a;b"), Text("c")],
    [Text(""), Text("a;b")],
  ])
  ignore(db.execute("CREATE TABLE zeros (value REAL)").unwrap())
  ignore(db.execute("INSERT INTO zeros VALUES (0), (-0.0), (0.0)").unwrap())
  assert_eq(db.execute("SELECT DISTINCT value FROM zeros").unwrap().rows, [
    [Real(0.0)],
  ])
}

///|
test "DISTINCT applies LIMIT and OFFSET after duplicate elimination" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE scores (score INTEGER)").unwrap())
  ignore(
    db.execute("INSERT INTO scores VALUES (1), (1), (2), (2), (3)").unwrap(),
  )
  assert_eq(
    db
    .execute(
      "SELECT DISTINCT score FROM scores ORDER BY score LIMIT 1 OFFSET 1",
    )
    .unwrap().rows,
    [[Integer(2L)]],
  )
}

///|
test "DISTINCT remains compatible with WHERE and rejects aggregate mixing" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE scores (score INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO scores VALUES (1), (1), (2), (3)").unwrap())
  assert_eq(
    db.execute("SELECT DISTINCT score FROM scores WHERE score > 1").unwrap().rows,
    [[Integer(2L)], [Integer(3L)]],
  )
  assert_true(parse("SELECT DISTINCT COUNT(*) FROM scores") is Err(_))
  assert_true(parse("SELECT DISTINCT FROM scores") is Err(_))
}
