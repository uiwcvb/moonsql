///|
test "external JSON consumer receives aliased query and aggregate columns" {
  let db = @lib.open(":memory:")
  ignore(db.execute("CREATE TABLE metrics (id INTEGER, score REAL)").unwrap())
  ignore(db.execute("INSERT INTO metrics VALUES (1, 4), (2, 8)").unwrap())
  assert_eq(
    db
    .execute(
      "SELECT id AS item_id, score AS value FROM metrics ORDER BY value DESC",
    )
    .unwrap()
    .to_json_string(),
    "{\"columns\":[\"item_id\",\"value\"],\"rows\":[[2,8],[1,4]]}",
  )
  assert_eq(
    db
    .execute("SELECT COUNT(*) AS total, AVG(score) AS average FROM metrics")
    .unwrap()
    .to_json_string(),
    "{\"columns\":[\"total\",\"average\"],\"rows\":[[2,6]]}",
  )
}
