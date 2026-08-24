///|
test "unknown WHERE columns return errors on empty and populated tables" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE items (id INTEGER, name TEXT)").unwrap()
  assert_true(db.execute("SELECT * FROM items WHERE missing = 1") is Err(_))
  let _ = db.execute("INSERT INTO items VALUES (1, 'one')").unwrap()
  let problem = db.execute("SELECT * FROM items WHERE missing = 1").unwrap_err()
  assert_eq(problem.message, "unknown column: missing")
}

///|
test "predicate errors do not partially update or delete" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE items (id INTEGER, name TEXT)").unwrap()
  let _ = db.execute("INSERT INTO items VALUES (1,'a'),(2,'b')").unwrap()
  assert_true(
    db.execute("UPDATE items SET name='changed' WHERE missing=1") is Err(_),
  )
  assert_eq(db.execute("SELECT name FROM items ORDER BY id").unwrap().rows, [
    [Text("a")],
    [Text("b")],
  ])
  assert_true(db.execute("DELETE FROM items WHERE missing=1") is Err(_))
  assert_eq(db.execute("SELECT * FROM items").unwrap().rows.length(), 2)
}

///|
test "boolean short circuit remains deterministic" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE items (id INTEGER)").unwrap()
  let _ = db.execute("INSERT INTO items VALUES (1)").unwrap()
  // Static column validation intentionally reports invalid references even
  // when runtime boolean short-circuiting would skip the branch.
  assert_true(
    db.execute("SELECT * FROM items WHERE id=1 OR missing=2") is Err(_),
  )
}
