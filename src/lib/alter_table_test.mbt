///|
test "external consumer can evolve a schema and query the new column" {
  let db = @lib.open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER, title TEXT)").unwrap())
  ignore(db.execute("INSERT INTO jobs VALUES (1, 'build')").unwrap())
  ignore(db.execute("ALTER TABLE jobs ADD COLUMN state TEXT").unwrap())
  ignore(
    db
    .execute("INSERT INTO jobs (id, title, state) VALUES (2, 'test', 'done')")
    .unwrap(),
  )
  assert_eq(
    db
    .execute("SELECT id,state FROM jobs ORDER BY id")
    .unwrap()
    .to_json_string(),
    "{\"columns\":[\"id\",\"state\"],\"rows\":[[1,null],[2,\"done\"]]}",
  )
}
