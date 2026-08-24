///|
test "external consumer receives defaults and structured constraint errors" {
  let db = @lib.open(":memory:")
  ignore(
    db
    .execute(
      "CREATE TABLE tasks (id INTEGER NOT NULL, state TEXT NOT NULL DEFAULT 'queued')",
    )
    .unwrap(),
  )
  ignore(db.execute("INSERT INTO tasks (id) VALUES (1)").unwrap())
  assert_eq(
    db.execute("SELECT * FROM tasks").unwrap().to_json_string(),
    "{\"columns\":[\"id\",\"state\"],\"rows\":[[1,\"queued\"]]}",
  )
  assert_true(db.execute("UPDATE tasks SET state = NULL") is Err(_))
}
