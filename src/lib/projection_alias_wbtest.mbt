///|
test "projection aliases parse format and explain" {
  let sql = "select id as user_id, score as rank from users order by rank desc"
  assert_eq(
    format_sql(sql).unwrap(),
    "SELECT id AS user_id, score AS rank FROM users ORDER BY rank DESC",
  )
  let ast = debug_ast(sql).unwrap()
  assert_true(ast.contains("id AS user_id"))
  assert_true(ast.contains("score AS rank"))
  let plan = render_plan(explain(sql).unwrap())
  assert_true(plan.contains("Project columns=id AS user_id,score AS rank"))
}

///|
test "ORDER BY resolves projected aliases before source columns" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE scores (id INTEGER, rank INTEGER)").unwrap())
  ignore(
    db.execute("INSERT INTO scores VALUES (1, 30), (2, 10), (3, 20)").unwrap(),
  )
  let result = db
    .execute("SELECT id AS rank FROM scores ORDER BY rank DESC")
    .unwrap()
  assert_eq(result.columns, ["rank"])
  assert_eq(result.rows, [[Integer(3L)], [Integer(2L)], [Integer(1L)]])
}

///|
test "ordinary and DISTINCT aliases preserve typed rows" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE labels (id INTEGER, name TEXT)").unwrap())
  ignore(
    db
    .execute("INSERT INTO labels VALUES (1, 'a'), (2, 'a'), (3, 'b')")
    .unwrap(),
  )
  let result = db
    .execute("SELECT DISTINCT name AS label FROM labels ORDER BY label")
    .unwrap()
  assert_eq(result.columns, ["label"])
  assert_eq(result.rows, [[Text("a")], [Text("b")]])
}

///|
test "aggregate aliases provide stable machine headings" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE values_table (score REAL)").unwrap())
  ignore(db.execute("INSERT INTO values_table VALUES (2), (5)").unwrap())
  let result = db
    .execute("SELECT COUNT(*) AS total, AVG(score) AS mean FROM values_table")
    .unwrap()
  assert_eq(result.columns, ["total", "mean"])
  assert_eq(result.rows, [[Integer(2L), Real(3.5)]])
  assert_eq(
    format_sql("SELECT COUNT(*) AS total FROM values_table").unwrap(),
    "SELECT COUNT(*) AS total FROM values_table",
  )
}

///|
test "ambiguous ORDER BY aliases and malformed AS are structured errors" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE pairs (left_value INTEGER, right_value INTEGER)")
    .unwrap(),
  )
  assert_true(
    db.execute(
      "SELECT left_value AS value, right_value AS value FROM pairs ORDER BY value",
    )
    is Err(_),
  )
  assert_true(parse("SELECT left_value AS FROM pairs") is Err(_))
  assert_true(parse("SELECT * AS everything FROM pairs") is Err(_))
}

///|
test "aliases remain output-only in predicates" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE users (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO users VALUES (1)").unwrap())
  assert_true(
    db.execute("SELECT id AS user_id FROM users WHERE user_id = 1") is Err(_),
  )
}
