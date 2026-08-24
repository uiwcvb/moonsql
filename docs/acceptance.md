# Reproducible acceptance checklist

This page separates locally reproducible evidence from hosting-dependent
evidence. Run all commands from the repository root with the current stable
MoonBit toolchain.

| Requirement | Local evidence |
|---|---|
| Valid MoonBit module | `moon check --target all --deny-warn --warn-list +73` |
| Behavior on all stable backends | `moon test --target all --deny-warn` |
| Benchmark portability | `moon bench --build-only --target all --deny-warn` |
| Native performance snapshot | `moon bench --target native --release --deny-warn` |
| Formatting | `moon fmt --check` |
| Public API snapshot | `moon info --target all && git diff --exit-code` |
| Native executable | `moon run src/main --target native -- --help` |
| Non-interactive SQL | `moon run src/main --target native -- --file :memory: --execute "SELECT ..."` |
| Non-interactive script | `moon run src/main --target native -- --file :memory: --read examples/quickstart.sql` |
| Stable machine output | append `--json` and decode the columns/row-array document |
| Package contents | `moon package --list` |
| 10,000-row CREATE→INSERT→WHERE→UPDATE→DELETE→DROP | `ten thousand row full SQL lifecycle` in `src/lib/scale_wbtest.mbt` |
| Multi-level B+Tree and page round trip | `src/lib/scale_wbtest.mbt` and `src/lib/moonsql_wbtest.mbt` |
| Corruption detection | named tests in `src/lib/pager_validation_wbtest.mbt` |
| Portable page snapshot restore and rejection | `src/lib/persistence_api_wbtest.mbt` |
| Checked temporary/backup generation recovery | `src/lib/generation_recovery_wbtest.mbt` and black-box `src/lib/generation_recovery_test.mbt` |
| Cross-process corrupt-primary fallback | `Cross-process generation recovery` in `.github/workflows/ci.yml` |
| Explicit dirty/flush lifecycle | `src/lib/persistence_api_wbtest.mbt` and `.save` |
| Checked close and storage-error propagation | `src/lib/persistence_api_wbtest.mbt` |
| Parameter binding, escaping, counts and legal positions | `src/lib/parameters_wbtest.mbt` |
| Reusable prepared binding plan and repeated execution | `src/lib/prepared_wbtest.mbt` |
| Public consumer can construct `Value` and use prepared workflow | black-box `src/lib/prepared_test.mbt` |
| SQL comments, script splitting, batch diagnostics and partial effects | `src/lib/sql_script_wbtest.mbt` |
| Public migration-style batch API | black-box `src/lib/sql_script_test.mbt` |
| Rerunnable DDL and schema-preserving no-op behavior | `src/lib/migration_wbtest.mbt` |
| Named multi-row INSERT reorder/NULL/error atomicity | white/black-box `src/lib/migration_*test.mbt` |
| NOT NULL/default parse/format, omitted-value fill, INSERT/UPDATE/ALTER atomicity, dump/schema and v3 persistence | `src/lib/column_constraints_wbtest.mbt` and black-box `src/lib/column_constraints_test.mbt` |
| UNIQUE parse/format, existing/batch/UPDATE/backfill atomicity, multiple NULLs, rename and v3 persistence | `src/lib/unique_constraint_wbtest.mbt` and black-box `src/lib/unique_constraint_test.mbt` |
| Backward reading of a physically reconstructed v2 catalog through the v3 decoder | `format v3 reader remains backward compatible with unconstrained v2 pages` |
| ALTER TABLE ADD COLUMN parse/format/plan, NULL backfill, atomic rejection and snapshot persistence | `src/lib/alter_table_wbtest.mbt` and black-box `src/lib/alter_table_test.mbt` |
| ALTER TABLE DROP COLUMN parse/format/plan, row rewrite, last-column guard, composition and snapshot persistence | `src/lib/drop_column_wbtest.mbt` and black-box `src/lib/drop_column_test.mbt` |
| ALTER TABLE table/column rename, collision atomicity, subsequent mutations and snapshot persistence | `src/lib/rename_schema_wbtest.mbt` and black-box `src/lib/rename_schema_test.mbt` |
| Negative INTEGER/REAL, Int64 bounds and non-negative pagination | `src/lib/negative_numbers_wbtest.mbt` |
| Predicate type checking and NULL three-valued logic | `src/lib/comparison_semantics_wbtest.mbt` |
| `IS NULL` / `IS NOT NULL` parse, format, plan and mutation semantics | `src/lib/null_predicates_wbtest.mbt` and black-box `src/lib/null_predicates_test.mbt` |
| `COUNT(*)` parse/format/plan, WHERE/NULL, empty and public JSON semantics | `src/lib/count_wbtest.mbt` and black-box `src/lib/count_test.mbt` |
| Single/multiple `COUNT/SUM/AVG/MIN/MAX`, NULL/empty/type/overflow/pagination semantics | `src/lib/aggregate_wbtest.mbt` and black-box `src/lib/aggregate_test.mbt` |
| `SELECT DISTINCT` projection/NULL/order/pagination and public API | `src/lib/distinct_wbtest.mbt` and black-box `src/lib/distinct_test.mbt` |
| SQL TEXT Unicode-scalar lexicographic predicates and ordering | `src/lib/comparison_semantics_wbtest.mbt` |
| Unicode LIKE/NOT LIKE wildcards, NULL/types/mutations and bound public API | `src/lib/like_wbtest.mbt` and black-box `src/lib/like_test.mbt` |
| IN/NOT IN numeric coercion, NULL semantics, types, mutations, format/plan and safe parameters | `src/lib/in_list_wbtest.mbt` and black-box `src/lib/in_list_test.mbt` |
| BETWEEN/NOT BETWEEN numeric/TEXT ranges, NULL short circuit, mutations, format/plan and parameters | `src/lib/between_wbtest.mbt` and black-box `src/lib/between_test.mbt` |
| Multi-column ORDER BY directions, Unicode/NULL ordering, stable ties, format/plan and public JSON | `src/lib/multi_order_wbtest.mbt` and black-box `src/lib/multi_order_test.mbt` |
| Column/aggregate AS headings, ORDER BY alias precedence, ambiguity and JSON transport | `src/lib/projection_alias_wbtest.mbt` and black-box `src/lib/projection_alias_test.mbt` |
| Malformed SQL never aborts parser/execute/REPL | `src/lib/parser_invalid_wbtest.mbt` |
| Predicate errors are validated before SELECT/UPDATE/DELETE | `src/lib/expression_errors_wbtest.mbt` |
| Statement error atomicity | named tests in `src/lib/atomicity_wbtest.mbt` |

Manual smoke test:

```text
CREATE TABLE users (id INTEGER, name TEXT, score REAL);
INSERT INTO users VALUES (1, 'Ada', 9), (2, 'Bob', 7.5);
INSERT INTO users VALUES (3, NULL, NULL);
CREATE TABLE jobs (id INTEGER NOT NULL UNIQUE, state TEXT NOT NULL DEFAULT 'queued');
INSERT INTO jobs (id) VALUES (1);
ALTER TABLE users ADD COLUMN note TEXT;
ALTER TABLE users DROP COLUMN note;
ALTER TABLE users ADD COLUMN note TEXT;
ALTER TABLE users RENAME COLUMN note TO comment;
ALTER TABLE users RENAME TO accounts;
SELECT * FROM users WHERE score >= 8 ORDER BY id DESC LIMIT 10 OFFSET 0;
SELECT id FROM users WHERE score IS NULL;
SELECT COUNT(*) FROM users WHERE score >= 8;
SELECT AVG(score) FROM users WHERE score IS NOT NULL;
SELECT COUNT(*), AVG(score), MIN(score), MAX(score) FROM users;
SELECT name FROM users WHERE name LIKE 'A%';
SELECT id FROM users WHERE id IN (1, 3, 5);
SELECT id FROM users WHERE score BETWEEN 8 AND 10;
SELECT id FROM users ORDER BY score DESC, name ASC, id ASC;
SELECT id AS user_id, score AS rank FROM users ORDER BY rank DESC;
SELECT COUNT(*) AS total, AVG(score) AS average FROM users;
SELECT DISTINCT name FROM users ORDER BY name;
.plan SELECT * FROM users WHERE score >= 8
.stats
.integrity
.pages
.dump
DROP TABLE users;
```

The native REPL smoke also covers a semicolon inside a multi-line quoted string,
dot-command interruption without buffer loss, a line-2 parser diagnostic, and
`.read examples/quickstart.sql` through real stdin.
The generation-recovery smoke writes two durable generations in separate native
processes, corrupts a byte in the primary image, opens a third process, verifies
that `.recovery` reports the backup, and confirms that only the previous valid
row is visible.
Separate CLI smoke tests exercise `--execute` and `--read` without stdin and
require query output plus a successful checked close.
JSON transport tests cover typed INTEGER/REAL/TEXT/NULL values, escaping,
statement ordering, DDL results, duplicate-safe row arrays, and a black-box
consumer workflow.

The repository host must separately show a green latest CI run on its default
branch, an OSI license, and a published mooncakes package matching `moon.mod`.
Those remote facts cannot be established by local test output alone.
