///|
test "lexer parses negative integer and real literals" {
  let tokens = lex("-12 -0.5").unwrap()
  assert_eq(tokens[0].kind, IntegerLiteral(-12L))
  assert_eq(tokens[1].kind, RealLiteral(-0.5))
}

///|
test "negative numbers store compare update and bind" {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE samples (id INTEGER, score REAL)").unwrap()
  let _ = db.execute("INSERT INTO samples VALUES (-2,-1.5),(1,2)").unwrap()
  assert_eq(
    db.execute("SELECT id FROM samples WHERE score < 0 ORDER BY id").unwrap().rows,
    [[Integer(-2L)]],
  )
  let _ = db
    .execute_params("UPDATE samples SET score=? WHERE id=?", [
      Real(-3.25),
      Integer(-2L),
    ])
    .unwrap()
  assert_eq(db.execute("SELECT score FROM samples WHERE id=-2").unwrap().rows, [
    [Real(-3.25)],
  ])
}

///|
test "negative pagination is rejected" {
  assert_true(parse("SELECT * FROM t LIMIT -1") is Err(_))
  assert_true(parse("SELECT * FROM t LIMIT 1 OFFSET -1") is Err(_))
}

///|
test "integer literal boundaries are checked" {
  assert_eq(
    lex("9223372036854775807").unwrap()[0].kind,
    IntegerLiteral(9223372036854775807L),
  )
  assert_eq(
    lex("-9223372036854775808").unwrap()[0].kind,
    IntegerLiteral(-9223372036854775807L - 1L),
  )
  assert_true(lex("9223372036854775808") is Err(_))
  assert_true(lex("-9223372036854775809") is Err(_))
}
