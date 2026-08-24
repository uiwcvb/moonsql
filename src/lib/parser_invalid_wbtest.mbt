///|
test "malformed statements return errors instead of aborting" {
  let cases = [
    "CREATE", "CREATE TABLE", "CREATE TABLE t", "CREATE TABLE t ()", "CREATE TABLE t (id)",
    "CREATE TABLE t (id INTEGER name TEXT)", "INSERT", "INSERT INTO", "INSERT INTO t",
    "INSERT INTO t VALUES", "INSERT INTO t VALUES ()", "INSERT INTO t VALUES (1,)",
    "INSERT INTO t VALUES (1", "SELECT", "SELECT *", "SELECT * FROM", "SELECT * FROM t WHERE",
    "SELECT * FROM t WHERE id =", "SELECT * FROM t WHERE id = 1 AND", "SELECT * FROM t ORDER",
    "SELECT * FROM t ORDER BY", "SELECT * FROM t LIMIT nope", "SELECT * FROM t LIMIT 1 OFFSET nope",
    "UPDATE", "UPDATE t", "UPDATE t SET", "UPDATE t SET name", "UPDATE t SET name =",
    "UPDATE t SET name = 'x' WHERE", "DELETE", "DELETE FROM", "DELETE FROM t WHERE",
    "DROP", "DROP TABLE",
  ]
  for sql in cases {
    assert_true(parse(sql) is Err(_))
  }
}

///|
test "malformed SQL errors retain source positions" {
  let missing_table = parse("SELECT * FROM").unwrap_err()
  assert_eq(missing_table.message, "expected identifier")
  assert_eq(missing_table.line, 1)
  assert_eq(missing_table.column, 14)
  let missing_value = parse("UPDATE t SET name =\n").unwrap_err()
  assert_eq(missing_value.message, "expected literal value")
  assert_eq(missing_value.line, 2)
  assert_eq(missing_value.column, 1)
  let dangling = parse("SELECT * FROM t\nWHERE id = 1 AND").unwrap_err()
  assert_eq(dangling.message, "expected expression")
  assert_eq(dangling.line, 2)
}

///|
test "execute and REPL preserve malformed SQL as structured errors" {
  let db = open(":memory:")
  let execute_problem = db.execute("SELECT * FROM").unwrap_err()
  assert_eq(execute_problem.message, "expected identifier")
  assert_eq(execute_problem.column, 14)
  let repl_problem = db.run_line("UPDATE t SET name =").unwrap_err()
  assert_eq(repl_problem.message, "expected literal value")
  assert_eq(repl_problem.line, 1)
}
