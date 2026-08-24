///|
test "public API exposes persisted UNIQUE behavior" {
  let db = @lib.open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE api_keys (id INTEGER UNIQUE, token TEXT UNIQUE)")
    .unwrap(),
  )
  ignore(db.execute("INSERT INTO api_keys VALUES (1, 'alpha')").unwrap())
  assert_true(db.execute("INSERT INTO api_keys VALUES (2, 'alpha')") is Err(_))
  let reopened = @lib.open_snapshot(db.snapshot().unwrap()).unwrap()
  assert_true(
    reopened.execute("INSERT INTO api_keys VALUES (1, 'beta')") is Err(_),
  )
}
