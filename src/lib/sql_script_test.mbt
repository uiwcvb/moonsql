///|
/// Black-box contract for migration-style batch execution.
test "public SQL batch workflow" {
  let db = open(":memory:")
  let results = db
    .execute_batch(
      "-- public API\nCREATE TABLE batch_api (id INTEGER);" +
      "INSERT INTO batch_api VALUES (9);SELECT * FROM batch_api;",
    )
    .unwrap()
  assert_eq(results.length(), 3)
  assert_eq(results[2].rows, [[Integer(9L)]])
}
