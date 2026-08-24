///|
test "multi-column ORDER BY formats and explains every key" {
  let source = "select id from scores order by team, score desc, name desc"
  assert_eq(
    format_sql(source).unwrap(),
    "SELECT id FROM scores ORDER BY team ASC, score DESC, name DESC",
  )
  let plan = render_plan(explain(source).unwrap())
  assert_true(plan.contains("Sort column=team direction=ASC"))
  assert_true(plan.contains("then=score DESC"))
  assert_true(plan.contains("then=name DESC"))
}

///|
test "multi-column ORDER BY applies mixed directions and Unicode collation" {
  let db = open(":memory:")
  ignore(
    db
    .execute(
      "CREATE TABLE scores (id INTEGER, team TEXT, score REAL, name TEXT)",
    )
    .unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO scores VALUES (1, 'fruit', 3, 'Ada'), (2, 'fruit', 3, '月球'), (3, 'fruit', 2, 'Cyd'), (4, 'veg', 4, 'Dan'), (5, 'veg', 4, 'Eve')",
    )
    .unwrap(),
  )
  assert_eq(
    db
    .execute("SELECT id FROM scores ORDER BY team ASC, score DESC, name DESC")
    .unwrap().rows,
    [[Integer(2L)], [Integer(1L)], [Integer(3L)], [Integer(5L)], [Integer(4L)]],
  )
}

///|
test "multi-column ORDER BY retains NULL rules and stable ties" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE events (id INTEGER, kind TEXT, rank INTEGER)")
    .unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO events VALUES (1, 'a', 2), (2, 'a', NULL), (3, 'a', 2), (4, 'b', NULL), (5, 'b', 1)",
    )
    .unwrap(),
  )
  assert_eq(
    db.execute("SELECT id FROM events ORDER BY kind ASC, rank ASC").unwrap().rows,
    [[Integer(2L)], [Integer(1L)], [Integer(3L)], [Integer(4L)], [Integer(5L)]],
  )
  assert_eq(
    db.execute("SELECT id FROM events ORDER BY kind DESC, rank DESC").unwrap().rows,
    [[Integer(5L)], [Integer(4L)], [Integer(1L)], [Integer(3L)], [Integer(2L)]],
  )
}

///|
test "multi-column ORDER BY validates every key and malformed lists" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE values_table (id INTEGER, label TEXT)").unwrap(),
  )
  assert_true(
    db.execute("SELECT id FROM values_table ORDER BY id, missing") is Err(_),
  )
  assert_true(parse("SELECT id FROM values_table ORDER BY id,") is Err(_))
  assert_true(
    parse("SELECT id FROM values_table ORDER BY id DESC name") is Err(_),
  )
  assert_true(
    parse("SELECT COUNT(*) FROM values_table ORDER BY id, label") is Err(_),
  )
}
