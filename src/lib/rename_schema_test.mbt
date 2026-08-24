///|
test "external consumer can run an additive and rename migration" {
  let db = @lib.open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO jobs VALUES (1)").unwrap())
  ignore(db.execute("ALTER TABLE jobs ADD COLUMN title TEXT").unwrap())
  ignore(db.execute("ALTER TABLE jobs RENAME COLUMN title TO summary").unwrap())
  ignore(db.execute("ALTER TABLE jobs RENAME TO tasks").unwrap())
  assert_eq(
    db.execute("SELECT id,summary FROM tasks").unwrap().to_json_string(),
    "{\"columns\":[\"id\",\"summary\"],\"rows\":[[1,null]]}",
  )
}
