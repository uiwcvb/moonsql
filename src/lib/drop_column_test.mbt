///|
test "external consumer can run a destructive schema migration explicitly" {
  let db = @lib.open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE jobs (id INTEGER, obsolete TEXT, title TEXT)")
    .unwrap(),
  )
  ignore(db.execute("INSERT INTO jobs VALUES (1, 'old', 'build')").unwrap())
  ignore(db.execute("ALTER TABLE jobs DROP COLUMN obsolete").unwrap())
  assert_eq(
    db.execute("SELECT * FROM jobs").unwrap().to_json_string(),
    "{\"columns\":[\"id\",\"title\"],\"rows\":[[1,\"build\"]]}",
  )
}
