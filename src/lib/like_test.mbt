///|
test "public bound LIKE query does not splice untrusted text" {
  let db = @lib.open(":memory:")
  ignore(db.execute("CREATE TABLE notes (body TEXT)").unwrap())
  ignore(
    db
    .execute("INSERT INTO notes VALUES ('MoonBit'), ('moonbit'), ('Moon SQL')")
    .unwrap(),
  )
  let result = db
    .execute_params("SELECT body FROM notes WHERE body LIKE ? ORDER BY body", [
      Text("Moon%"),
    ])
    .unwrap()
  assert_eq(result.columns, ["body"])
  assert_eq(
    result.to_json_string(),
    "{\"columns\":[\"body\"],\"rows\":[[\"Moon SQL\"],[\"MoonBit\"]]}",
  )
}
