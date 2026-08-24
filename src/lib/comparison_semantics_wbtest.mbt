///|
test "incompatible WHERE types are rejected before scanning" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE items (id INTEGER, label TEXT)").unwrap()
  let empty_problem = db
    .execute("SELECT * FROM items WHERE id = '1'")
    .unwrap_err()
  assert_eq(empty_problem.message, "cannot compare INTEGER with TEXT")
  let _ = db.execute("INSERT INTO items VALUES (1,'one')").unwrap()
  assert_true(db.execute("SELECT * FROM items WHERE label > 1") is Err(_))
}

///|
test "incompatible predicates cannot mutate rows" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE items (id INTEGER, label TEXT)").unwrap()
  let _ = db.execute("INSERT INTO items VALUES (1,'one'),(2,'two')").unwrap()
  assert_true(db.execute("UPDATE items SET label='bad' WHERE id='1'") is Err(_))
  assert_true(db.execute("DELETE FROM items WHERE label=2") is Err(_))
  assert_eq(db.execute("SELECT * FROM items ORDER BY id").unwrap().rows, [
    [Integer(1L), Text("one")],
    [Integer(2L), Text("two")],
  ])
}

///|
test "numeric INTEGER to REAL comparison remains implicit" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE samples (id INTEGER, score REAL)").unwrap()
  let _ = db.execute("INSERT INTO samples VALUES (1,1),(2,2.5)").unwrap()
  assert_eq(
    db.execute("SELECT id FROM samples WHERE score >= 2 ORDER BY id").unwrap().rows,
    [[Integer(2L)]],
  )
}

///|
test "NULL comparisons produce unknown and filter out" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE samples (id INTEGER, label TEXT)").unwrap()
  let _ = db.execute("INSERT INTO samples VALUES (1,NULL),(2,'two')").unwrap()
  assert_eq(
    db.execute("SELECT * FROM samples WHERE label=NULL").unwrap().rows,
    [],
  )
  assert_eq(db.execute("SELECT * FROM samples WHERE NULL=NULL").unwrap().rows, [])
  assert_eq(
    db.execute("SELECT id FROM samples WHERE label=NULL OR id=2").unwrap().rows,
    [[Integer(2L)]],
  )
  assert_eq(
    db.execute("SELECT * FROM samples WHERE NOT label=NULL").unwrap().rows,
    [],
  )
}

///|
test "NULL boolean AND and OR follow three-valued logic" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE samples (id INTEGER)").unwrap()
  let _ = db.execute("INSERT INTO samples VALUES (1),(2)").unwrap()
  assert_eq(
    db.execute("SELECT id FROM samples WHERE id=NULL AND id=1").unwrap().rows,
    [],
  )
  assert_eq(
    db.execute("SELECT id FROM samples WHERE id=NULL OR id=1").unwrap().rows,
    [[Integer(1L)]],
  )
}

///|
test "TEXT ordering is lexicographic rather than length-first" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE words (value TEXT)").unwrap())
  ignore(
    db
    .execute("INSERT INTO words VALUES ('test'), ('build'), ('aa'), ('z')")
    .unwrap(),
  )
  assert_eq(
    db.execute("SELECT value FROM words ORDER BY value").unwrap().rows,
    [[Text("aa")], [Text("build")], [Text("test")], [Text("z")]],
  )
  assert_eq(
    db
    .execute("SELECT value FROM words WHERE value < 'test' ORDER BY value")
    .unwrap().rows,
    [[Text("aa")], [Text("build")]],
  )
}
