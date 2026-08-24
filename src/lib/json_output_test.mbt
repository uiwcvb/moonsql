///|
test "public result JSON workflow" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE api_json (id INTEGER, body TEXT)"))
  ignore(db.execute("INSERT INTO api_json VALUES (1, NULL)"))
  let result = db.execute("SELECT * FROM api_json").unwrap()
  assert_true(result.to_json_string().contains("\"rows\":[[1,null]]"))
}
