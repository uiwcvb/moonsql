///|
/// Exercises the promised SQL path at realistic scale instead of testing the
/// B+Tree and pager in isolation. Batching keeps the test deterministic while
/// still sending all 10,000 rows through lexing, parsing, coercion, and execute.
test "ten thousand row full SQL lifecycle" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE events (id INTEGER, label TEXT, score REAL)"))
  for batch = 0; batch < 100; batch = batch + 1 {
    let sql = StringBuilder::new()
    sql.write_string("INSERT INTO events VALUES ")
    for offset = 0; offset < 100; offset = offset + 1 {
      if offset > 0 {
        sql.write_string(",")
      }
      let id = batch * 100 + offset
      sql.write_string(
        "(" +
        id.to_string() +
        ",'row-" +
        id.to_string() +
        "'," +
        id.to_string() +
        ")",
      )
    }
    assert_true(db.execute(sql.to_string()) is Ok(_))
  }
  let tail = db
    .execute("SELECT id FROM events WHERE id >= 9990 ORDER BY id DESC")
    .unwrap()
  assert_eq(tail.rows.length(), 10)
  assert_eq(tail.rows[0], [Integer(9999L)])
  assert_true(
    db.execute("UPDATE events SET score=1.5 WHERE id >= 9990") is Ok(_),
  )
  assert_eq(
    db.execute("SELECT id FROM events WHERE score=1.5").unwrap().rows.length(),
    10,
  )
  assert_true(db.execute("DELETE FROM events WHERE id < 5000") is Ok(_))
  assert_eq(db.execute("SELECT * FROM events").unwrap().rows.length(), 5000)
  assert_true(db.execute("DROP TABLE events") is Ok(_))
  assert_true(db.execute("SELECT * FROM events") is Err(_))
}

///|
test "btree splits a full root into ordered children" {
  let tree = BTree::new()
  for id = 0; id < 100; id = id + 1 {
    ignore(tree.append([Integer(id.to_int64())]))
  }
  assert_false(tree.root.val.leaf)
  assert_true(tree.root.val.children.length() > 1)
  let rows = tree.rows()
  assert_eq(rows.length(), 100)
  for id = 0; id < rows.length(); id = id + 1 {
    assert_eq(rows[id].0, id.to_int64() + 1L)
    assert_eq(rows[id].1, [Integer(id.to_int64())])
  }
}
