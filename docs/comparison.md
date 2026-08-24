# Project boundary and differentiation

`moonsql` is an embedded database engine, not a SQLite binding, SQL parser, or
database-driver facade. Its core path—lexer, parser, type checker, executor,
B+Tree, and page codec—is implemented in MoonBit and is testable on every
MoonBit backend.

| Category | Typical responsibility | `moonsql` boundary |
|---|---|---|
| [`mizchi/sqlite`](https://mooncakes.io/docs/mizchi/sqlite) and [`moonbit-community/sqlite3`](https://github.com/moonbit-community/sqlite3.mbt) | Bind an existing SQLite implementation through native/host facilities | No FFI, vendored SQLite, or host database; the parser, executor, pager, and B+Tree are implemented here |
| [`moonbit-community/sqlparser`](https://github.com/moonbit-community/sqlparser) | Turn SQL text into an extensible AST | Parsing is one stage; statements are type-checked, executed, and persisted by the same library |
| `moondb` / `moonorm` driver stack | Define driver/query/ORM abstractions and delegate storage to a backend such as SQLite | `Connection` owns tables, execution, B+Tree rows, checked page images, and native recovery generations |
| Full production databases | Transactions, indexes, joins, concurrency, recovery | Intentionally out of the 0.1 MVP; limitations are stated rather than emulated |

The portable persistence API is an important distinction. `snapshot()` emits the
same checksummed, page-aligned database image used by native files, and
`open_snapshot()` validates and restores it without filesystem access. A browser
or WASM host can therefore store the image in IndexedDB or another host-managed
store without a native shim. Native callers use `open(path)` and `flush()`.
Native flush additionally verifies a temporary generation before replacement,
preserves the previous checksum-valid generation, and exposes the selected
recovery source. This is a tested small-engine recovery protocol, not a claim of
SQLite-style durability, WAL, or atomic commit.
For application safety, `execute_params` also provides typed positional values
and `PreparedStatement` reuses the safe binding scan without claiming a cached
B+Tree execution plan, row-stepping cursor, or SQLite-compatible API.
Unlike parser-only packages, the documented NULL rules are exercised through
SELECT, UPDATE, DELETE, formatting and plan inspection: ordinary comparisons
remain three-valued while `IS NULL` / `IS NOT NULL` are queryable predicates.
Column-level `NOT NULL`, `UNIQUE`, and literal `DEFAULT` are enforced by the
mutation engine, not merely retained in an AST. Named INSERT, UPDATE and ADD
COLUMN stage all constraint checks against a complete candidate table before
mutation; UNIQUE permits multiple NULLs. Catalog format v3 persists the metadata
while the decoder continues to accept checksum-valid v2 images.
For shell and CI use, the same engine is available through non-interactive
`--execute` and `--read` modes; these are execution/persistence paths rather
than a wrapper that delegates SQL to an installed database binary.
Rerunnable `IF [NOT] EXISTS` DDL and schema-ordered named INSERTs make that path
usable for small application bootstraps without pretending to provide a full
migration framework or transactional DDL.
`ALTER TABLE ... ADD COLUMN` additionally supports the most common additive
schema evolution: existing B+Tree rows receive NULL and the evolved catalog is
preserved by native files and portable snapshots. It deliberately does not
claim constraint rewriting, transactional DDL, or a migration DSL.
Column removal is deliberately narrower than a general migration framework: it
rewrites one table atomically from the connection's view, preserves row keys,
rejects the last column, and persists through the same checked page image.
Table and column rename complete the safe small-project migration path while
preserving rows and checked page snapshots. Destination collisions fail before
catalog mutation rather than silently replacing another table or column.
The scalar aggregate family (`COUNT(*)`, `COUNT(column)`, SUM, AVG, MIN and MAX)
can be combined in one result row after the same typed WHERE pipeline and
remains visible in the
formatter, AST and plan tooling. NULL behavior, numeric type checks and INTEGER
SUM overflow are engine semantics rather than delegated host behavior. This
does not claim GROUP BY or mixed ordinary/aggregate projection semantics.
`SELECT DISTINCT` is implemented at the projected-row boundary, including NULL
tuples and post-deduplication pagination. Together with explicit Unicode-scalar
TEXT collation, this adds query semantics that parser-only packages and host
database bindings necessarily delegate elsewhere.
The `%/_` LIKE matcher is also implemented in the engine over Unicode scalar
values and participates in the same pre-scan type validation and NULL logic;
it is not delegated to a host regex or database library.
IN/NOT IN value lists use that typed comparison pipeline and implement the SQL
rule where an unmatched NULL candidate yields unknown. This is intentionally a
bounded value-list predicate, not a claim of subquery support.
BETWEEN/NOT BETWEEN similarly reuse typed comparisons and boolean three-valued
short circuit instead of applying an incorrect blanket NULL rule.
Multi-key ORDER BY is executed inside the engine with independent directions,
Unicode/NULL comparison rules and a deterministic original-row tie breaker;
parser-only and driver-contract packages necessarily leave that behavior to a backend.
The public `QueryResult::to_json_string` contract and CLI `--json` mode expose
typed, duplicate-column-safe results without requiring a database-driver facade.
Explicit column and aggregate aliases give that transport stable application-facing
headings, and ORDER BY can reuse a unique projected name without leaking aliases
into WHERE/schema resolution.

This is an original implementation. No SQLite or other database-engine source
code was copied or translated. The named comparisons above were rechecked on
2026-08-23 and are referenced only to make the scope clear; they are not claims
that those projects are inferior or interchangeable.

## Honest limitations

- No multi-statement transactions, WAL, crash-safe atomic rename, or fsync yet;
  checked temporary/backup generations reduce but do not eliminate crash loss.
- No JOIN, GROUP BY, subqueries, secondary indexes, foreign keys, or concurrency.
- The B+Tree is row-id keyed; query predicates currently scan rows.

These constraints keep the project useful as an embeddable teaching, browser,
and small-tool database while leaving a concrete upgrade path.
