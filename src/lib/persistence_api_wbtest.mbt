///|
fn snapshot_fixture(rows : Int) -> Connection {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE records (id INTEGER, label TEXT)"))
  for id = 0; id < rows; id = id + 1 {
    ignore(
      db.execute("INSERT INTO records VALUES (" + id.to_string() + ",'item')"),
    )
  }
  db
}

///|
test "portable snapshot restores schema rows and multilevel tree" {
  let db = snapshot_fixture(100)
  let image = db.snapshot().unwrap()
  assert_true(image.length() % PAGE_SIZE == 0)
  let restored = open_snapshot(image).unwrap()
  assert_eq(restored.table_names(), ["records"])
  assert_eq(
    restored.schema("records"),
    Some("CREATE TABLE records (id INTEGER, label TEXT);"),
  )
  let rows = restored
    .execute("SELECT id FROM records WHERE id >= 95 ORDER BY id")
    .unwrap().rows
  assert_eq(rows.length(), 5)
  assert_eq(rows[0], [Integer(95L)])
  assert_true(restored.integrity_check().ok)
}

///|
test "snapshot is independent from later mutations" {
  let db = snapshot_fixture(2)
  let before = db.snapshot().unwrap()
  ignore(db.execute("INSERT INTO records VALUES (3,'later')"))
  let restored = open_snapshot(before).unwrap()
  assert_eq(restored.execute("SELECT * FROM records").unwrap().rows.length(), 2)
}

///|
test "open snapshot rejects truncated and corrupt images" {
  let image = snapshot_fixture(2).snapshot().unwrap()
  assert_true(open_snapshot(image[:100].to_owned()) is Err(_))
  let corrupt = image.to_array()
  corrupt[PAGE_SIZE + 8] = (corrupt[PAGE_SIZE + 8].to_int() ^ 1).to_byte()
  assert_true(open_snapshot(Bytes::from_array(corrupt)) is Err(_))
}

///|
test "flush exposes dirty state and memory snapshot workflow" {
  let db = open(":memory:")
  assert_false(db.needs_flush())
  ignore(db.execute("CREATE TABLE t (id INTEGER)"))
  assert_true(db.needs_flush())
  assert_eq(db.flush(), Ok(()))
  assert_false(db.needs_flush())
  assert_eq(db.run_line(".save"), Ok("nothing to save (:memory:)"))
}

///|
test "snapshot and flush reject a closed connection" {
  let db = snapshot_fixture(1)
  db.close()
  assert_true(db.snapshot() is Err(_))
  assert_true(db.flush() is Err(_))
}

///|
test "close checked is idempotent and rejects later execution" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE t (id INTEGER)").unwrap()
  assert_true(db.close_checked() is Ok(_))
  assert_true(db.close_checked() is Ok(_))
  assert_true(db.execute("SELECT * FROM t") is Err(_))
}

///|
test "close checked surfaces pending storage errors" {
  let db : Connection = {
    path: ":memory:",
    tables: Map([]),
    closed: false,
    dirty: false,
    storage_error: Some("simulated write failure"),
    recovery_source: None,
  }
  let problem = db.close_checked().unwrap_err()
  assert_true(problem.message.contains("simulated write failure"))
  assert_true(db.close_checked() is Ok(_))
}
