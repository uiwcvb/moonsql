///|
test "multi-row insert is atomic on type error" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE items (id INTEGER, name TEXT)"))
  assert_true(
    db.execute("INSERT INTO items VALUES (1, 'ok'), ('bad', 'no')") is Err(_),
  )
  assert_eq(db.execute("SELECT * FROM items").unwrap().rows.length(), 0)
}

///|
test "multi-row insert is atomic on width error" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE items (id INTEGER, name TEXT)"))
  assert_true(db.execute("INSERT INTO items VALUES (1, 'ok'), (2)") is Err(_))
  assert_eq(db.execute("SELECT * FROM items").unwrap().rows.length(), 0)
}

///|
test "update is atomic when an assignment is unknown" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE items (id INTEGER, name TEXT)"))
  ignore(db.execute("INSERT INTO items VALUES (1, 'before'), (2, 'before')"))
  assert_true(
    db.execute("UPDATE items SET name='after', missing=1 WHERE id >= 1")
    is Err(_),
  )
  let result = db.execute("SELECT name FROM items ORDER BY id").unwrap()
  assert_eq(result.rows, [[Text("before")], [Text("before")]])
}

///|
test "update is atomic when an assignment has the wrong type" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE items (id INTEGER, name TEXT)"))
  ignore(db.execute("INSERT INTO items VALUES (1, 'before'), (2, 'before')"))
  assert_true(
    db.execute("UPDATE items SET name='after', id='bad' WHERE id >= 1")
    is Err(_),
  )
  let result = db.execute("SELECT id,name FROM items ORDER BY id").unwrap()
  assert_eq(result.rows, [
    [Integer(1L), Text("before")],
    [Integer(2L), Text("before")],
  ])
}

///|
test "diagnostic dot commands expose plans stats pages and integrity" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE items (id INTEGER, name TEXT)"))
  ignore(db.execute("INSERT INTO items VALUES (1, 'Ada'), (2, 'Bob')"))
  assert_true(
    db
    .run_line(".plan SELECT * FROM items WHERE id=1")
    .unwrap()
    .contains("Scan"),
  )
  assert_true(db.run_line(".stats").unwrap().contains("rows=2"))
  assert_true(db.run_line(".integrity").unwrap().has_prefix("ok ("))
  let pages = db.run_line(".pages").unwrap()
  assert_true(pages.contains("kind=superblock"))
  assert_true(pages.contains("kind=leaf"))
}

///|
test "plan command requires SQL" {
  let db = open(":memory:")
  assert_true(db.run_line(".plan") is Err(_))
}
