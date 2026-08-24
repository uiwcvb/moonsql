# Positional parameters

Application code should prefer `Connection::execute_params` to building SQL by
concatenating user values.

```moonbit
let db = @lib.open(":memory:")
ignore(db.execute("CREATE TABLE notes (id INTEGER, body TEXT)").unwrap())
ignore(db.execute_params(
  "INSERT INTO notes VALUES (?, ?)",
  [Integer(1L), Text("it's data, not SQL")],
).unwrap())
let rows = db.execute_params(
  "SELECT body FROM notes WHERE id = ?",
  [Integer(1L)],
).unwrap()

let insert = db.prepare("INSERT INTO notes VALUES (?, ?)").unwrap()
ignore(db.execute_prepared(
  insert,
  [Integer(2L), Text("prepared once, safely rebound")],
).unwrap())
```

Parameters are positional and one-based in diagnostics. They accept every
`Value` variant and are allowed only in value positions:

- INSERT `VALUES` cells;
- UPDATE assignment values;
- WHERE expressions;
- LIMIT and OFFSET.

They cannot replace table names, column names, projections, keywords, or syntax.
Text is encoded with SQL doubled-quote escaping, so content such as
`x'); DROP TABLE t; --` remains one text value. A `?` inside a quoted SQL string
is ordinary text, not a placeholder. Missing, unused, and identifier-position
parameters return `SqlError` with a source line and column.

Text quoting scans every Unicode scalar and doubles every apostrophe. The same
encoder is used by parameter binding and database dumps, and placeholders work
inside `IN (?, ...)` lists exactly as other WHERE values do.

`prepare` performs the quote/keyword/placeholder scan once, rejects illegal
placeholder positions, validates the SQL shape, and records exact parameter
locations. `PreparedStatement::bind` and `Connection::execute_prepared` reuse
that binding plan. The bound statement still passes through the ordinary parser,
schema checker, type checker, and executor on each call. This is not a cached
B+Tree query plan and does not claim SQLite statement/finalize semantics.
