///|
/// Black-box contract for querying NULL from downstream packages.
test "public NULL predicate workflow" {
  let db = open(":memory:")
  ignore(
    db.execute("CREATE TABLE public_nulls (id INTEGER, note TEXT);").unwrap(),
  )
  ignore(
    db
    .execute("INSERT INTO public_nulls VALUES (1, NULL), (2, 'set');")
    .unwrap(),
  )
  assert_eq(
    db.execute("SELECT id FROM public_nulls WHERE note IS NULL;").unwrap().rows,
    [[Integer(1L)]],
  )
}
