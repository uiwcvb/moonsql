///|
test "column constraints parse format and debug deterministically" {
  let formatted = format_sql(
    "create table users (id integer not null, name text default 'anon', score real default 1 not null)",
  ).unwrap()
  assert_eq(
    formatted, "CREATE TABLE users (id INTEGER NOT NULL, name TEXT DEFAULT 'anon', score REAL NOT NULL DEFAULT 1)",
  )
  let ast = debug_ast(formatted).unwrap()
  assert_true(ast.contains("id: INTEGER NOT NULL"))
  assert_true(ast.contains("name: TEXT DEFAULT 'anon'"))
}

///|
test "named INSERT applies typed defaults and enforces NOT NULL" {
  let db = open(":memory:")
  ignore(
    db
    .execute(
      "CREATE TABLE users (id INTEGER NOT NULL, name TEXT NOT NULL DEFAULT 'anonymous', score REAL DEFAULT 0)",
    )
    .unwrap(),
  )
  ignore(db.execute("INSERT INTO users (id) VALUES (1), (2)").unwrap())
  assert_eq(db.execute("SELECT * FROM users ORDER BY id").unwrap().rows, [
    [Integer(1L), Text("anonymous"), Real(0.0)],
    [Integer(2L), Text("anonymous"), Real(0.0)],
  ])
  let before = db.snapshot().unwrap()
  assert_true(
    db.execute("INSERT INTO users (name) VALUES ('missing id')") is Err(_),
  )
  assert_true(db.execute("INSERT INTO users VALUES (3, NULL, 1)") is Err(_))
  assert_eq(db.snapshot().unwrap(), before)
}

///|
test "UPDATE rejects NULL before replacing any rows" {
  let db = open(":memory:")
  ignore(
    db
    .execute("CREATE TABLE users (id INTEGER NOT NULL, name TEXT NOT NULL)")
    .unwrap(),
  )
  ignore(
    db.execute("INSERT INTO users VALUES (1, 'Ada'), (2, 'Grace')").unwrap(),
  )
  let before = db.snapshot().unwrap()
  let problem = db
    .execute("UPDATE users SET name = NULL WHERE id >= 1")
    .unwrap_err()
  assert_true(problem.message.contains("NOT NULL constraint failed"))
  assert_eq(db.snapshot().unwrap(), before)
}

///|
test "ADD COLUMN backfills defaults and rejects impossible NOT NULL migration" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE users (id INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO users VALUES (1), (2)").unwrap())
  ignore(
    db
    .execute("ALTER TABLE users ADD COLUMN active INTEGER NOT NULL DEFAULT 1")
    .unwrap(),
  )
  assert_eq(db.execute("SELECT * FROM users ORDER BY id").unwrap().rows, [
    [Integer(1L), Integer(1L)],
    [Integer(2L), Integer(1L)],
  ])
  let before = db.snapshot().unwrap()
  assert_true(
    db.execute("ALTER TABLE users ADD COLUMN required TEXT NOT NULL") is Err(_),
  )
  assert_eq(db.snapshot().unwrap(), before)
}

///|
test "empty tables may add NOT NULL columns but future inserts must provide them" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE jobs (id INTEGER)").unwrap())
  ignore(db.execute("ALTER TABLE jobs ADD COLUMN title TEXT NOT NULL").unwrap())
  assert_true(db.execute("INSERT INTO jobs (id) VALUES (1)") is Err(_))
  ignore(db.execute("INSERT INTO jobs VALUES (1, 'build')").unwrap())
  assert_eq(db.execute("SELECT * FROM jobs").unwrap().rows, [
    [Integer(1L), Text("build")],
  ])
}

///|
test "invalid defaults and duplicate constraints fail at parse time" {
  assert_true(parse("CREATE TABLE t (id INTEGER DEFAULT 'wrong')") is Err(_))
  assert_true(
    parse("CREATE TABLE t (id INTEGER NOT NULL DEFAULT NULL)") is Err(_),
  )
  assert_true(
    parse("CREATE TABLE t (id INTEGER DEFAULT 1 DEFAULT 2)") is Err(_),
  )
  assert_true(parse("CREATE TABLE t (id INTEGER NOT NULL NOT NULL)") is Err(_))
}

///|
test "constraint metadata and defaults survive page snapshots and dumps" {
  let db = open(":memory:")
  ignore(
    db
    .execute(
      "CREATE TABLE jobs (id INTEGER NOT NULL, title TEXT NOT NULL DEFAULT 'untitled')",
    )
    .unwrap(),
  )
  ignore(db.execute("INSERT INTO jobs (id) VALUES (1)").unwrap())
  let image = db.snapshot().unwrap()
  assert_eq(inspect_superblock(image).unwrap().version, 3)
  let reopened = open_snapshot(image).unwrap()
  assert_eq(
    reopened.schema("jobs"),
    Some(
      "CREATE TABLE jobs (id INTEGER NOT NULL, title TEXT NOT NULL DEFAULT 'untitled');",
    ),
  )
  ignore(reopened.execute("INSERT INTO jobs (id) VALUES (2)").unwrap())
  assert_eq(
    reopened.execute("SELECT title FROM jobs ORDER BY id").unwrap().rows,
    [[Text("untitled")], [Text("untitled")]],
  )
  assert_true(
    reopened.dump().unwrap().contains("title TEXT NOT NULL DEFAULT 'untitled'"),
  )
}

///|
test "duplicate CREATE columns are rejected without creating a table" {
  let db = open(":memory:")
  assert_true(db.execute("CREATE TABLE bad (id INTEGER, id TEXT)") is Err(_))
  assert_eq(db.table_names(), [])
}

///|
fn rewrite_unconstrained_v3_as_v2(image : Bytes) -> Bytes {
  let header = inspect_superblock(image).unwrap()
  let source = slice_page(image, header.catalog_page)
  let reader : ByteReader = { data: source, pos: 1 }
  let writer : ByteWriter = { data: [] }
  writer.u8(1)
  let tables = reader.u16()
  writer.u16(tables)
  for _table = 0; _table < tables; _table = _table + 1 {
    writer.text(reader.text())
    let columns = reader.u16()
    writer.u16(columns)
    writer.u32(reader.u32())
    writer.u32(reader.u32())
    for _column = 0; _column < columns; _column = _column + 1 {
      writer.text(reader.text())
      writer.u8(reader.u8())
      let flags = reader.u8()
      if (flags & 2) != 0 {
        ignore(reader.value())
      }
    }
  }
  let bytes = image.to_array()
  let catalog = seal_page(writer.page().unwrap())
  for index, byte in catalog.iter2() {
    bytes[header.catalog_page * PAGE_SIZE + index] = byte
  }
  let old_header = slice_page(image, 0).to_array()
  old_header[8] = (2 : Int).to_byte()
  old_header[9] = (0 : Int).to_byte()
  let sealed_header = seal_page(old_header)
  for index, byte in sealed_header.iter2() {
    bytes[index] = byte
  }
  Bytes::from_array(bytes)
}

///|
test "format v3 reader remains backward compatible with unconstrained v2 pages" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE legacy (id INTEGER, title TEXT)").unwrap())
  ignore(db.execute("INSERT INTO legacy VALUES (1, 'kept')").unwrap())
  let legacy = rewrite_unconstrained_v3_as_v2(db.snapshot().unwrap())
  assert_eq(inspect_superblock(legacy).unwrap().version, 2)
  assert_true(validate_page_image(legacy).valid)
  let reopened = open_snapshot(legacy).unwrap()
  assert_eq(reopened.execute("SELECT * FROM legacy").unwrap().rows, [
    [Integer(1L), Text("kept")],
  ])
  assert_eq(
    reopened.schema("legacy"),
    Some("CREATE TABLE legacy (id INTEGER, title TEXT);"),
  )
}
