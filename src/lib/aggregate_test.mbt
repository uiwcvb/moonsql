///|
test "public scalar aggregate API and JSON transport" {
  let db = @lib.open(":memory:")
  ignore(db.execute("CREATE TABLE invoices (amount REAL)").unwrap())
  ignore(db.execute("INSERT INTO invoices VALUES (2), (3.5), (NULL)").unwrap())
  let total = db.execute("SELECT SUM(amount) FROM invoices").unwrap()
  assert_eq(total.columns, ["SUM(amount)"])
  inspect(
    total.to_json_string(),
    content="{\"columns\":[\"SUM(amount)\"],\"rows\":[[5.5]]}",
  )
}

///|
test "public multi-aggregate result remains duplicate-column-safe JSON" {
  let db = @lib.open(":memory:")
  ignore(db.execute("CREATE TABLE invoices (amount INTEGER)").unwrap())
  ignore(db.execute("INSERT INTO invoices VALUES (2), (4), (NULL)").unwrap())
  let result = db
    .execute(
      "SELECT COUNT(*), COUNT(amount), SUM(amount), AVG(amount) FROM invoices",
    )
    .unwrap()
  assert_eq(result.columns, [
    "COUNT(*)", "COUNT(amount)", "SUM(amount)", "AVG(amount)",
  ])
  assert_eq(
    result.to_json_string(),
    "{\"columns\":[\"COUNT(*)\",\"COUNT(amount)\",\"SUM(amount)\",\"AVG(amount)\"],\"rows\":[[3,2,6,3]]}",
  )
}
