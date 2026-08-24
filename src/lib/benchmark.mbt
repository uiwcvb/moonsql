///|
test "bench: parse and bind complex SELECT" (b : @bench.T) {
  let sql = "SELECT id,name FROM events WHERE score >= ? AND name <> ? ORDER BY id DESC LIMIT ? OFFSET ?"
  let params = [Real(7.5), Text("ignored"), Integer(20L), Integer(5L)]
  b.bench(name="parse_bind_select", fn() {
    match bind_params(sql, params) {
      Ok(bound) =>
        match parse(bound) {
          Ok(_) => b.keep(bound.length())
          Err(problem) => b.keep(problem.message.length())
        }
      Err(problem) => b.keep(problem.message.length())
    }
  })
}

///|
test "bench: bind a reusable prepared statement" (b : @bench.T) {
  let statement = prepare(
    "SELECT id,name FROM events WHERE score >= ? AND name <> ? ORDER BY id DESC LIMIT ? OFFSET ?",
  ).unwrap()
  let params = [Real(7.5), Text("ignored"), Integer(20L), Integer(5L)]
  b.bench(name="prepared_bind", fn() {
    match statement.bind(params) {
      Ok(bound) => b.keep(bound.length())
      Err(problem) => b.keep(problem.message.length())
    }
  })
}

///|
test "bench: scan one thousand rows" (b : @bench.T) {
  let db = open(":memory:")
  let _ = db.execute("CREATE TABLE events (id INTEGER, name TEXT, score REAL)")
  let insert = StringBuilder::new()
  insert.write_string("INSERT INTO events VALUES ")
  for i = 0; i < 1000; i = i + 1 {
    if i > 0 {
      insert.write_char(',')
    }
    insert.write_string(
      "(" +
      i.to_string() +
      ",'event-" +
      i.to_string() +
      "'," +
      (i % 10).to_string() +
      ")",
    )
  }
  let _ = db.execute(insert.to_string())
  b.bench(
    name="where_order_limit_1000",
    fn() {
      match
        db.execute(
          "SELECT id,name FROM events WHERE score>=7 ORDER BY id DESC LIMIT 25",
        ) {
        Ok(result) => b.keep(result.rows.length())
        Err(problem) => b.keep(problem.message.length())
      }
    },
    count=5,
  )
}
