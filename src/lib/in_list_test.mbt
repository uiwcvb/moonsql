///|
test "public parameter binding supports IN lists without SQL splicing" {
  let db = @lib.open(":memory:")
  ignore(db.execute("CREATE TABLE notes (id INTEGER, body TEXT)").unwrap())
  ignore(
    db
    .execute("INSERT INTO notes VALUES (1, 'safe'), (2, 'two'), (3, 'three')")
    .unwrap(),
  )
  let result = db
    .execute_params(
      "SELECT id,body FROM notes WHERE id IN (?, ?) ORDER BY id",
      [Integer(1L), Integer(3L)],
    )
    .unwrap()
  assert_eq(
    result.to_json_string(),
    "{\"columns\":[\"id\",\"body\"],\"rows\":[[1,\"safe\"],[3,\"three\"]]}",
  )
  let hostile_bound = @lib.bind_params(
    "SELECT id FROM notes WHERE body IN (?, ?)",
    [Text("safe'), (999, 'injected"), Text("missing")],
  ).unwrap()
  inspect(
    hostile_bound,
    content="SELECT id FROM notes WHERE body IN ('safe''), (999, ''injected', 'missing')",
  )
  let hostile = match db.execute(hostile_bound) {
    Ok(value) => value
    Err(problem) => abort(problem.message)
  }
  assert_eq(hostile.rows, [])
}
