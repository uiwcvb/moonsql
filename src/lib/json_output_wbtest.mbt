///|
test "query result JSON preserves types nulls and escapes" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE values_json (id INTEGER, label TEXT, score REAL)"),
  )
  ignore(
    db.execute(
      "INSERT INTO values_json VALUES (1, 'quote\" and newline', 1.5), (2, NULL, NULL)",
    ),
  )
  let result = db
    .execute("SELECT id,label,score FROM values_json ORDER BY id")
    .unwrap()
  assert_eq(
    result.to_json_string(),
    "{\"columns\":[\"id\",\"label\",\"score\"],\"rows\":[[1,\"quote\\\" and newline\",1.5],[2,null,null]]}",
  )
}

///|
test "batch JSON includes DDL and query results in statement order" {
  let db = open(":memory:")
  let results = db
    .execute_batch(
      "CREATE TABLE transport (id INTEGER); INSERT INTO transport VALUES (7); SELECT * FROM transport;",
    )
    .unwrap()
  assert_eq(
    query_results_to_json(results),
    "[{\"columns\":[],\"rows\":[]},{\"columns\":[],\"rows\":[]},{\"columns\":[\"id\"],\"rows\":[[7]]}]",
  )
}
