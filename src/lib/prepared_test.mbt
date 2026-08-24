///|
/// Black-box contract: consumers can prepare, inspect arity, and execute
/// repeatedly without depending on the private binding representation.
test "public prepared statement workflow" {
  let db = open(":memory:")
  ignore(db.execute("CREATE TABLE public_api (id INTEGER);").unwrap())
  let statement = db.prepare("INSERT INTO public_api VALUES (?);").unwrap()
  assert_eq(statement.parameter_count(), 1)
  ignore(db.execute_prepared(statement, [Integer(7L)]).unwrap())
  assert_eq(db.execute("SELECT id FROM public_api;").unwrap().rows, [
    [Integer(7L)],
  ])
}
