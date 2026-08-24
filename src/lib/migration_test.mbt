///|
/// Black-box contract for an application-owned, rerunnable schema bootstrap.
test "public idempotent migration and named insert workflow" {
  let db = open(":memory:")
  ignore(
    db
    .execute_batch(
      "CREATE TABLE IF NOT EXISTS settings (name TEXT, priority INTEGER);" +
      "CREATE TABLE IF NOT EXISTS settings (ignored REAL);" +
      "INSERT INTO settings (priority, name) VALUES (10, 'primary');" +
      "DROP TABLE IF EXISTS retired;",
    )
    .unwrap(),
  )
  assert_eq(db.execute("SELECT * FROM settings").unwrap().rows, [
    [Text("primary"), Integer(10L)],
  ])
}
