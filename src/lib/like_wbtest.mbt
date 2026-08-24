///|
test "LIKE matcher handles SQL wildcards and Unicode scalars" {
  let cases = [
    ("MoonBit", "MoonBit", true),
    ("MoonBit", "Moon%", true),
    ("MoonBit", "%Bit", true),
    ("MoonBit", "M%nB_t", true),
    ("MoonBit", "Moon_", false),
    ("", "%", true),
    ("", "_", false),
    ("月球🌙", "月_🌙", true),
    ("月球🌙", "__", false),
    ("Ada", "ada", false),
  ]
  for case in cases {
    let (text, pattern, expected) = case
    assert_eq(sql_like_matches(text, pattern), expected)
  }
}

///|
test "LIKE and NOT LIKE parse format plan and filter rows" {
  let source = "select name from people where name not like 'A_%' order by name"
  assert_eq(
    format_sql(source).unwrap(),
    "SELECT name FROM people WHERE name NOT LIKE 'A_%' ORDER BY name ASC",
  )
  assert_true(
    render_plan(explain(source).unwrap()).contains("name NOT LIKE 'A_%'"),
  )
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE people (id INTEGER, name TEXT)").unwrap())
  ignore(
    db
    .execute(
      "INSERT INTO people VALUES (1, 'Ada'), (2, 'Alan'), (3, 'Grace'), (4, '月球🌙'), (5, NULL)",
    )
    .unwrap(),
  )
  assert_eq(
    db.execute("SELECT name FROM people WHERE name LIKE 'A%'").unwrap().rows,
    [[Text("Ada")], [Text("Alan")]],
  )
  assert_eq(
    db.execute("SELECT name FROM people WHERE name LIKE '月_🌙'").unwrap().rows,
    [[Text("月球🌙")]],
  )
  assert_eq(
    db.execute("SELECT name FROM people WHERE name NOT LIKE 'A%'").unwrap().rows,
    [[Text("Grace")], [Text("月球🌙")]],
  )
}

///|
test "LIKE keeps NULL unknown and validates operand types before scanning" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE values_table (id INTEGER, label TEXT)").unwrap(),
  )
  ignore(
    db.execute("INSERT INTO values_table VALUES (1, NULL), (2, 'x')").unwrap(),
  )
  assert_eq(
    db
    .execute("SELECT COUNT(*) FROM values_table WHERE label LIKE NULL")
    .unwrap().rows,
    [[Integer(0L)]],
  )
  assert_true(
    db.execute("SELECT * FROM values_table WHERE id LIKE '1%'") is Err(_),
  )
  assert_true(
    db.execute("SELECT * FROM values_table WHERE label LIKE 1") is Err(_),
  )
  assert_true(parse("SELECT * FROM values_table WHERE label NOT 'x'") is Err(_))
  assert_true(parse("SELECT * FROM values_table WHERE label LIKE") is Err(_))
}

///|
test "LIKE predicates apply consistently to UPDATE and DELETE" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (name TEXT, state TEXT)").unwrap())
  ignore(
    db
    .execute(
      "INSERT INTO jobs VALUES ('build-linux', 'new'), ('build-web', 'new'), ('test', 'new')",
    )
    .unwrap(),
  )
  ignore(
    db
    .execute("UPDATE jobs SET state = 'ready' WHERE name LIKE 'build-%'")
    .unwrap(),
  )
  ignore(db.execute("DELETE FROM jobs WHERE name NOT LIKE 'build-%'").unwrap())
  assert_eq(db.execute("SELECT state FROM jobs ORDER BY state").unwrap().rows, [
    [Text("ready")],
    [Text("ready")],
  ])
}
