///|
test "scalar aggregates parse, format, outline and plan" {
  let cases = [
    ("select count(score) from events", "SELECT COUNT(score) FROM events"),
    ("select sum(score) from events", "SELECT SUM(score) FROM events"),
    ("select avg(score) from events", "SELECT AVG(score) FROM events"),
    ("select min(score) from events", "SELECT MIN(score) FROM events"),
    ("select max(score) from events", "SELECT MAX(score) FROM events"),
  ]
  for case in cases {
    let (source, formatted) = case
    assert_eq(format_sql(source).unwrap(), formatted)
    assert_true(debug_ast(source).unwrap().contains("projection: "))
    assert_true(
      render_plan(explain(source).unwrap()).contains("Project columns="),
    )
  }
}

///|
test "aggregates ignore NULL and retain useful result types" {
  let db = open(":memory:")
  ignore(
    db
    .execute(
      "CREATE TABLE metrics (id INTEGER, amount INTEGER, ratio REAL, label TEXT)",
    )
    .unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO metrics VALUES (1, 10, 1.5, 'z'), (2, NULL, 2, 'aa'), (3, -4, NULL, 'b')",
    )
    .unwrap(),
  )
  assert_eq(db.execute("SELECT COUNT(amount) FROM metrics").unwrap().rows, [
    [Integer(2L)],
  ])
  assert_eq(db.execute("SELECT SUM(amount) FROM metrics").unwrap().rows, [
    [Integer(6L)],
  ])
  assert_eq(db.execute("SELECT SUM(ratio) FROM metrics").unwrap().rows, [
    [Real(3.5)],
  ])
  assert_eq(db.execute("SELECT AVG(amount) FROM metrics").unwrap().rows, [
    [Real(3.0)],
  ])
  assert_eq(db.execute("SELECT MIN(label) FROM metrics").unwrap().rows, [
    [Text("aa")],
  ])
  assert_eq(db.execute("SELECT MAX(label) FROM metrics").unwrap().rows, [
    [Text("z")],
  ])
}

///|
test "aggregate WHERE, empty-input and LIMIT semantics are SQL-like" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE metrics (id INTEGER, amount INTEGER)").unwrap(),
  )
  ignore(
    db.execute("INSERT INTO metrics VALUES (1, NULL), (2, 7), (3, 12)").unwrap(),
  )
  assert_eq(
    db.execute("SELECT SUM(amount) FROM metrics WHERE id >= 2").unwrap().rows,
    [[Integer(19L)]],
  )
  assert_eq(
    db.execute("SELECT AVG(amount) FROM metrics WHERE id > 99").unwrap().rows,
    [[Null]],
  )
  assert_eq(
    db.execute("SELECT MIN(amount) FROM metrics WHERE id > 99").unwrap().rows,
    [[Null]],
  )
  assert_eq(
    db.execute("SELECT COUNT(amount) FROM metrics WHERE id > 99").unwrap().rows,
    [[Integer(0L)]],
  )
  assert_eq(
    db.execute("SELECT MAX(amount) FROM metrics LIMIT 0").unwrap().rows,
    [],
  )
  assert_eq(
    db.execute("SELECT MAX(amount) FROM metrics OFFSET 1").unwrap().rows,
    [],
  )
}

///|
test "aggregate validation rejects invalid shapes and integer overflow" {
  for
    source in [
      "SELECT SUM(*) FROM events", "SELECT AVG() FROM events", "SELECT DISTINCT SUM(value) FROM events",
      "SELECT MAX(value) FROM events ORDER BY value",
    ] {
    assert_true(parse(source) is Err(_))
  }
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE values_table (n INTEGER, text_value TEXT)")
    .unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO values_table VALUES (9223372036854775807, 'a'), (1, 'b')",
    )
    .unwrap(),
  )
  assert_true(db.execute("SELECT SUM(n) FROM values_table") is Err(_))
  assert_true(db.execute("SELECT AVG(text_value) FROM values_table") is Err(_))
  assert_true(db.execute("SELECT COUNT(missing) FROM values_table") is Err(_))
}

///|
test "multiple scalar aggregates share one filtered scan result" {
  let sql = "select count(*), count(amount), sum(amount), avg(amount), min(label), max(label) from metrics where id >= 2 limit 1"
  assert_eq(
    format_sql(sql).unwrap(),
    "SELECT COUNT(*), COUNT(amount), SUM(amount), AVG(amount), MIN(label), MAX(label) FROM metrics WHERE id >= 2 LIMIT 1",
  )
  assert_true(
    render_plan(explain(sql).unwrap()).contains(
      "Project columns=COUNT(*),COUNT(amount),SUM(amount),AVG(amount),MIN(label),MAX(label)",
    ),
  )
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE metrics (id INTEGER, amount INTEGER, label TEXT)")
    .unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO metrics VALUES (1, 5, 'z'), (2, NULL, 'beta'), (3, 9, 'alpha'), (4, -3, NULL)",
    )
    .unwrap(),
  )
  let result = db.execute(sql).unwrap()
  assert_eq(result.columns, [
    "COUNT(*)", "COUNT(amount)", "SUM(amount)", "AVG(amount)", "MIN(label)", "MAX(label)",
  ])
  assert_eq(result.rows, [
    [
      Integer(3L),
      Integer(2L),
      Integer(6L),
      Real(3.0),
      Text("alpha"),
      Text("beta"),
    ],
  ])
}

///|
test "multiple aggregates keep single-row pagination and fail atomically" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE metrics (amount INTEGER, label TEXT)").unwrap(),
  )
  assert_eq(
    db.execute("SELECT COUNT(*), SUM(amount), MIN(label) FROM metrics").unwrap().rows,
    [[Integer(0L), Null, Null]],
  )
  assert_eq(
    db.execute("SELECT COUNT(*), SUM(amount) FROM metrics LIMIT 0").unwrap().rows,
    [],
  )
  assert_eq(
    db.execute("SELECT COUNT(*), SUM(amount) FROM metrics OFFSET 1").unwrap().rows,
    [],
  )
  assert_true(parse("SELECT COUNT(*), amount FROM metrics") is Err(_))
  assert_true(parse("SELECT amount, COUNT(*) FROM metrics") is Err(_))
  assert_true(db.execute("SELECT COUNT(*), AVG(label) FROM metrics") is Err(_))
}
