# SQL scripts and batches

`Connection::execute_batch` runs migration-style SQL text using the same parser,
type checker, executor, and persistence state as `execute`.

```moonbit
let results = db.execute_batch(
  #|-- comments may contain semicolons;
  #|CREATE TABLE IF NOT EXISTS jobs (id INTEGER, name TEXT);
  #|INSERT INTO jobs (name, id) VALUES ('build;test', 1);
  #|SELECT * FROM jobs;
).unwrap()
```

The scanner recognizes SQL doubled single quotes and `--` line comments. Only a
semicolon outside both contexts ends a statement. Empty and comment-only chunks
are ignored. Parser errors carry their line and column in the original script and
their message begins with the one-based batch statement number.

The return array contains one `QueryResult` per executed statement, including
empty results for mutations. Execution is fail-fast but **not transactional**:
successful statements before an error remain applied. Callers that need recovery
can take `snapshot()` first and restore with `open_snapshot()`.

`CREATE TABLE IF NOT EXISTS` and `DROP TABLE IF EXISTS` make schema setup and
cleanup rerunnable. They do not suppress malformed schemas or other errors.
Named INSERT lists help migrations remain stable when a table has optional
columns; omitted values use the column DEFAULT or NULL, while duplicate or unknown names
reject the complete statement before any row is appended.

The native REPL accepts multi-statement pastes and exposes `.read FILE.sql`.
[`examples/quickstart.sql`](../examples/quickstart.sql) is a runnable script.
