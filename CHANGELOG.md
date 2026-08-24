# Changelog

## 0.1.1 - 2026-08-23

- Add persisted column-level `UNIQUE` with SQL NULL semantics and atomic checks
  across existing rows, multi-row INSERT, UPDATE, and ADD COLUMN backfill.
- Add enforced `NOT NULL` and typed literal `DEFAULT` across CREATE/ALTER,
  named INSERT, UPDATE, schema/dump output and atomic failure paths. Persist the
  metadata in format v3 while retaining verified backward decoding of v2 pages.
- Add atomic `ALTER TABLE ... DROP [COLUMN]` with row-key preservation,
  last-column protection, formatter/plan support and snapshot coverage.
- Add atomic `ALTER TABLE ... RENAME TO` and `RENAME COLUMN ... TO ...`
  migrations with formatter/plan, mutation and snapshot persistence coverage.
- Add ordinary/aggregate `AS` result headings and unique projected-name
  resolution in ORDER BY, including ambiguity, formatter, plan and JSON tests.
- Add `ALTER TABLE ... ADD [COLUMN]` with NULL backfill, duplicate-column
  atomicity, formatter/AST/plan integration and persisted snapshot coverage.
- Add deterministic multi-column ORDER BY with independent directions,
  Unicode/NULL comparison, stable ties, formatter, plan, JSON and CLI coverage.
- Add typed `BETWEEN` / `NOT BETWEEN` for numeric and TEXT ranges with exact
  SQL three-valued short circuit, parameters, mutations, formatting and plans.
- Add typed `IN` / `NOT IN` value lists with numeric coercion, SQL NULL
  semantics, parameters, mutation queries, formatting, plans, CI, and demo coverage.
- Fix SQL text encoding to double every apostrophe during parameter binding and
  dumps, with an adversarial multi-apostrophe black-box regression.
- Add Unicode-scalar `LIKE` / `NOT LIKE` with `%` and `_` wildcards, NULL and
  type semantics, parameter binding, mutation queries, formatting and plans.
- Add composable `COUNT/SUM/AVG/MIN/MAX` scalar projections with shared WHERE
  input, NULL/empty semantics, numeric validation, checked INTEGER overflow,
  single-row pagination, and JSON/CLI coverage.
- Add `SELECT DISTINCT` for full-row and named projections, with NULL-aware
  duplicate elimination before LIMIT/OFFSET and formatter/plan/CLI coverage.
- Use Unicode-scalar lexicographic TEXT ordering for SQL predicates and ORDER BY
  instead of MoonBit's general length-first String ordering.
- Add rerunnable `CREATE TABLE IF NOT EXISTS` / `DROP TABLE IF EXISTS` and
  named multi-row INSERT with schema reordering, NULL fill, and atomic errors.
- Add checked `.tmp`/`.bak` generations, startup fallback, an observable recovery
  source, unit/black-box tests, and a cross-process corruption CI smoke.
- Add `IS NULL` and `IS NOT NULL` across lexer, AST, parser, formatter,
  type-checker, executor, plan output, mutation tests, and the public API test.
- Add tested non-interactive `--execute/-e` and `--read` CLI actions with
  multi-statement output, checked persistence close, and failure exit status.
- Add typed public result/batch JSON serialization and a non-interactive
  `--json` mode with NULL and escaping coverage.
- Add reusable `PreparedStatement` binding plans with preparation-time syntax
  checks, repeated execution, exact parameter diagnostics, and benchmarks.
- Export `Value` constructors for real downstream parameter use and cover the
  documented workflow from a black-box consumer test.
- Add SQL `--` comments, comment-aware multi-statement batches, absolute batch
  diagnostics, multi-statement REPL rendering, and `.read FILE.sql`.
- Add portable checked page snapshots, restoration, explicit `flush`, and `.save`.
- Add typed positional parameters with escaping and source-position diagnostics.
- Support negative INTEGER/REAL literals, reject negative pagination, and
  diagnose INTEGER literals outside the Int64 range.
- Reject incompatible predicate types before execution and implement NULL
  comparison/NOT/AND/OR unknown semantics.
- Preserve REPL newlines and quoted semicolons, prevent dot-command buffer loss,
  and expose checked close/write errors.
- Replace parser/expression abort paths with structured errors and validate
  predicate columns before mutation or scanning.
- Add portable build-checked benchmarks and a documented native reference run.
- Make multi-row INSERT and UPDATE validation statement-atomic.
- Activate multi-level B+Tree splitting and fix internal-node separator movement.
- Add a 10,000-row full SQL lifecycle regression test.
- Add `.plan`, `.stats`, `.integrity`, and `.pages` diagnostic commands.
- Enforce stricter all-backend CI, formatting, generated-interface, CLI, and
  package checks.
- Fix native REPL compilation on the current MoonBit character model.

## 0.1.0

- Initial pure-MoonBit SQL engine with the documented SQL subset, typed rows,
  B+Tree-backed tables, checksummed 4096-byte page images, native REPL, and
  cross-backend library tests.
