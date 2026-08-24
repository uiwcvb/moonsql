///|
test "lexer skips SQL line comments and preserves following source location" {
  let tokens = lex("-- heading; ignored\nSELECT * FROM users; -- tail").unwrap()
  assert_eq(tokens[0].kind, Keyword("SELECT"))
  assert_eq(tokens[0].line, 2)
  assert_eq(tokens[0].column, 1)
}

///|
test "script splitter ignores semicolons in strings and comments" {
  let statements = split_sql_statements(
    "-- setup; not a boundary\nCREATE TABLE notes (body TEXT);\n" +
    "INSERT INTO notes VALUES ('a;b'); -- another ; comment\n" +
    "SELECT * FROM notes;",
  )
  assert_eq(statements.length(), 3)
  assert_true(statements[0].contains("CREATE TABLE"))
  assert_true(statements[1].contains("'a;b'"))
  assert_true(statements[2].contains("SELECT"))
}

///|
test "execute batch runs a commented migration and returns every result" {
  let db = open(":memory:")
  let results = db
    .execute_batch(
      "-- create application data\n" +
      "CREATE TABLE notes (id INTEGER, body TEXT);\n" +
      "INSERT INTO notes VALUES (1, 'semi;colon'), (2, 'plain');\n" +
      "-- read it back; this semicolon is ignored\n" +
      "SELECT body FROM notes ORDER BY id;",
    )
    .unwrap()
  assert_eq(results.length(), 3)
  assert_eq(results[2].rows, [[Text("semi;colon")], [Text("plain")]])
}

///|
test "batch parser errors report absolute line and statement index" {
  let db = open(":memory:")
  let problem = db
    .execute_batch(
      "CREATE TABLE ok (id INTEGER);\n" +
      "INSERT INTO ok VALUES (1);\n" +
      "SELECT FROM ok;",
    )
    .unwrap_err()
  assert_eq(problem.line, 3)
  assert_true(problem.column > 1)
  assert_true(problem.message.has_prefix("batch statement 3: "))
}

///|
test "batch failure keeps prior effects because batches are not transactions" {
  let db = open(":memory:")
  assert_true(
    db.execute_batch(
      "CREATE TABLE durable (id INTEGER); INSERT INTO durable VALUES ('bad');",
    )
    is Err(_),
  )
  assert_eq(db.table_names(), ["durable"])
  assert_eq(db.execute("SELECT * FROM durable;").unwrap().rows.length(), 0)
}

///|
test "comment aware SQL readiness ignores false semicolon boundaries" {
  assert_false(sql_ready("-- only a comment;"))
  assert_false(sql_ready("SELECT 'still;open"))
  assert_false(sql_ready("SELECT * FROM notes -- comment;"))
  assert_true(sql_ready("SELECT * FROM notes; -- trailing comment;"))
  assert_true(sql_ready("SELECT 'a;b';\n-- trailing comment with ;\n"))
}

///|
test "REPL run_line accepts a multi-statement paste" {
  let db = open(":memory:")
  let output = db
    .run_line(
      "CREATE TABLE pasted (id INTEGER); INSERT INTO pasted VALUES (7); SELECT * FROM pasted;",
    )
    .unwrap()
  assert_eq(output, "OK\nOK\nid\n7")
}

///|
test "empty and comment-only batches are no-ops" {
  let db = open(":memory:")
  assert_eq(db.execute_batch("  \n-- nothing; here\n").unwrap().length(), 0)
  assert_eq(
    db.run_line(".read").unwrap_err().message,
    ".read requires a SQL file",
  )
}
