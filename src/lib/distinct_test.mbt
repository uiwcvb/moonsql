///|
/// Black-box contract for duplicate elimination through the public API.
test "public SELECT DISTINCT returns stable typed rows" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE events (kind TEXT, score REAL)").unwrap())
  ignore(
    db
    .execute(
      "INSERT INTO events VALUES ('build', 1), ('build', 1.0), ('test', 2)",
    )
    .unwrap(),
  )
  let result = db
    .execute("SELECT DISTINCT kind, score FROM events ORDER BY kind")
    .unwrap()
  assert_eq(result.columns, ["kind", "score"])
  assert_eq(result.rows, [[Text("build"), Real(1.0)], [Text("test"), Real(2.0)]])
}
