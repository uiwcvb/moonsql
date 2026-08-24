///|
/// Black-box contract for the first aggregate supported by the public engine.
test "public COUNT star result and JSON transport" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER, state TEXT)").unwrap())
  ignore(
    db
    .execute("INSERT INTO jobs VALUES (1, 'ready'), (2, 'done'), (3, 'ready')")
    .unwrap(),
  )
  let result = db
    .execute("SELECT COUNT(*) FROM jobs WHERE state = 'ready'")
    .unwrap()
  assert_eq(result.columns, ["COUNT(*)"])
  assert_eq(result.rows, [[Integer(2L)]])
  assert_eq(
    result.to_json_string(),
    "{\"columns\":[\"COUNT(*)\"],\"rows\":[[2]]}",
  )
}
