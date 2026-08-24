///|
test "public parameter binding supports BETWEEN bounds" {
  let db = @lib.open(":memory:")
  ignore(db.execute("CREATE TABLE metrics (id INTEGER, score REAL)").unwrap())
  ignore(
    db.execute("INSERT INTO metrics VALUES (1, 1), (2, 2.5), (3, 4)").unwrap(),
  )
  let result = db
    .execute_params(
      "SELECT id FROM metrics WHERE score BETWEEN ? AND ? ORDER BY id",
      [Integer(1L), Real(2.5)],
    )
    .unwrap()
  assert_eq(
    result.to_json_string(),
    "{\"columns\":[\"id\"],\"rows\":[[1],[2]]}",
  )
}
