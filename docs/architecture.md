# Architecture

## Parse-to-execute pipeline

1. `lexer.mbt` scans the source into positioned tokens. Keywords are ASCII case-insensitive; identifier spelling is preserved. SQL strings use doubled-quote escaping.
2. `parser.mbt` is recursive descent. Boolean precedence is `NOT`, comparison, `AND`, `OR`. It rejects trailing input and returns structured positions.
3. `ast.mbt` separates projection, expressions, ordering and statement kinds.
4. `executor.mbt` resolves columns against a table schema, coerces only INTEGER to REAL, filters, sorts, projects, eliminates `DISTINCT` duplicates, evaluates scalar aggregates, slices and mutates rows.
5. `btree.mbt` owns monotonically generated row IDs and sorted leaves. Full nodes split at their median. UPDATE and DELETE compact by rebuilding until a page free-list exists.

`ALTER TABLE ... ADD COLUMN` is an executor-owned schema migration. It first
copies every stored row with the typed default or a trailing NULL, then replaces the row tree and
extends the catalog schema only after duplicate-table/column checks succeed.
The ordinary pager encoder therefore persists the evolved schema and row arity
without a separate side format.
`ALTER TABLE ... DROP COLUMN` resolves and validates the source column before
constructing a complete replacement schema and replacement row set. It preserves
the B+Tree row keys, rejects unknown columns and refuses to produce a zero-column
table. Only after all rows are rewritten successfully are schema and tree swapped.
Table rename moves the same table value between catalog keys only after target
collision checks. Column rename replaces one schema entry without rewriting row
values. Both therefore reuse the checked snapshot/file format and fail before
mutation when a source is missing or destination already exists.

`execute_params` adds a value-only binding stage before lexing. It recognizes
quoted SQL strings, escapes every `Value` variant as a literal, rejects
identifier-position placeholders, then sends the resulting SQL through the same
parser/type checker/executor pipeline. `prepare` retains the pre-scanned literal
segments and placeholder locations, validates the SQL shape with neutral probe
values, and lets repeated binds avoid rescanning. It is deliberately not an AST
or storage execution-plan cache: schema and type checks still run against the
target connection on every execution.

`sql_script.mbt` is the shared script boundary for the library and REPL. Its
single-pass scanner recognizes doubled-quote strings and `--` comments, splits
only real statement terminators, retains source origins, and adjusts parser
diagnostics back to the whole script. `execute_batch` calls ordinary `execute`
for every chunk, so it preserves all schema/type/storage checks. Earlier effects
remain if a later statement fails; no transaction is implied.

## Invariants

- Every stored row has exactly the schema's arity and types.
- Adding a column preserves that invariant by default/NULL-backfilling every existing
  row before exposing the extended schema. A non-empty table rejects a new NOT
  NULL column without a non-NULL default; duplicate columns leave both rows
  and the snapshot byte-for-byte unchanged.
- Rename operations preserve row IDs and values; destination collisions leave
  the catalog and encoded snapshot unchanged.
- INTEGER/REAL comparisons share the documented numeric coercion. TEXT compares
  only with TEXT using Unicode-scalar lexicographic order; incompatible predicate types fail before scanning or mutation.
  Ordinary NULL comparisons produce unknown, with SQL-style NOT/AND/OR
  propagation. `IS NULL` and `IS NOT NULL` are dedicated two-valued predicates,
  so callers can intentionally select or mutate nullable rows.
- Column constraints are executor invariants, not parser decorations. NOT NULL,
  typed DEFAULT, and column UNIQUE are checked against the complete prospective
  table before INSERT, UPDATE, or ADD COLUMN mutates the B+Tree. UNIQUE skips
  NULL values per SQL semantics. `.integrity` independently checks stored rows,
  default metadata, nullability, and duplicate unique values.
- LIKE and NOT LIKE require TEXT operands, preserve NULL unknown, and match
  Unicode scalar values with `%` for any sequence and `_` for one character.
  Matching is case-sensitive and uses constant auxiliary space.
- IN and NOT IN validate every candidate before scanning. A match wins;
  otherwise a NULL candidate makes the predicate unknown. INTEGER and REAL
  candidates share numeric coercion while TEXT compares only with TEXT.
- BETWEEN and NOT BETWEEN expand to the same typed `>= AND <=` expression
  pipeline, preserving SQL short-circuit truth tables when one bound is NULL.
- Leaf keys are ascending; internal keys delimit child ranges.
- ORDER BY resolves every key before scanning, compares keys left-to-right with
  independent directions, and uses original B+Tree row order as the final tie
  breaker. NULL and Unicode TEXT rules therefore remain deterministic.
- Projection and aggregate `AS` names affect only result headings. ORDER BY may
  resolve a unique output name to its source column; ambiguous duplicate aliases
  are rejected, and WHERE continues to resolve only stored schema columns.
- SELECT evaluates WHERE on full rows before projection. Scalar aggregates then
  consume the matches: `COUNT(*)` counts rows, `COUNT(column)` counts non-NULL
  values, and SUM/AVG/MIN/MAX ignore NULL. Empty SUM/AVG/MIN/MAX return NULL;
  INTEGER SUM preserves its type and reports overflow, AVG returns REAL, and
  MIN/MAX preserve the column type. Multiple aggregate projections share the
  same filtered row set and produce one result row. LIMIT/OFFSET apply to that
  row; ORDER BY and mixing ordinary columns remain rejected because GROUP BY is
  out of scope.
- `SELECT DISTINCT` sorts full matching rows first when requested, projects the
  requested columns, removes duplicate projected rows (including duplicate NULL
  tuples), then applies OFFSET/LIMIT. The stable result contract is independent
  of hidden row IDs. A type-tagged, length-prefixed row-key set keeps duplicate
  elimination average-linear in the number of matches without conflating
  INTEGER, REAL, TEXT, separators inside strings, or NULL.
- INSERT validates and coerces its complete row batch before appending. A named
  column list is resolved once, rejects duplicates/unknown names, reorders input
  into schema order, and fills omitted columns with their typed default or NULL. UPDATE
  resolves/coerces every assignment and builds replacement rows before swapping
  the tree. These guarantees prevent partial statement effects without claiming
  multi-statement transactions.
- Connection methods reject operations after `close`.

## Persistence

The project intentionally has no `extern "c"`. `open(path)` validates and decodes a page-aligned binary image (format v3, with backward v2 decoding: every 4096B page is sealed with a 32-bit checksum, so corrupted files surface as `storage_error`). v3 adds nullable/default metadata to catalog columns; row pages are unchanged. `flush()` first writes and re-decodes `path.tmp`, copies a valid current primary to `path.bak`, writes and re-decodes the new primary, then removes the temporary file on a best-effort basis. Startup checks a valid temporary generation first, then the primary, then the backup. Recovery marks the connection dirty so the selected generation can be made primary; `recovery_source()` and `.recovery` expose that state instead of hiding it.

The synchronous `moonbitlang/x/fs` API used by the native CLI does not expose atomic rename or fsync. The checked two-generation protocol therefore narrows corruption loss and is exercised across processes, but is not advertised as an atomic commit or transaction. `:memory:` performs no I/O. `snapshot()` exposes the identical checked page image and `open_snapshot()` restores it, allowing WASM/browser hosts to provide IndexedDB or another storage boundary without FFI. `.integrity` combines logical invariants with an encode/decode round trip, while `.pages` exposes the pending physical image.

Transaction upgrade path: reserve two superblock slots, add generation numbers, extend the checksum scheme, then implement copy-on-write dirty pages plus a WAL. This is deliberately a TODO rather than pretending the current single-writer design is transactional.
