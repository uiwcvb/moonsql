///|
test "external consumer receives deterministic multi-key ordering" {
  let db = @lib.open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE tasks (id INTEGER, state TEXT, priority INTEGER)")
    .unwrap(),
  )
  ignore(
    db
    .execute(
      "INSERT INTO tasks VALUES (1, 'open', 1), (2, 'done', 3), (3, 'open', 3), (4, 'done', 3)",
    )
    .unwrap(),
  )
  let result = db
    .execute(
      "SELECT id,state FROM tasks ORDER BY state ASC, priority DESC, id ASC",
    )
    .unwrap()
  assert_eq(
    result.to_json_string(),
    "{\"columns\":[\"id\",\"state\"],\"rows\":[[2,\"done\"],[4,\"done\"],[3,\"open\"],[1,\"open\"]]}",
  )
}
