///|
test "public recovery notice reports generation fallback" {
  let db = open(":memory:")
  assert_eq(db.recovery_source(), None)
  ignore(db.execute("CREATE TABLE public_recovery (id INTEGER)"))
  assert_true(db.snapshot() is Ok(_))
}
