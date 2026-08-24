# REPL contract

Prompt: `moonsql> ` (continuation `   ...> `). SQL accumulates with its original
newlines until a semicolon outside a single-quoted string or `--` line comment;
doubled quotes are recognized. A trailing statement at EOF still runs. Results print a header and
pipe-separated values. Errors use `error:line:column: message`.

A dot command is accepted only when no SQL is pending. Entering one in the
middle of a statement reports an error and preserves the pending SQL instead of
discarding it. `.quit`, EOF, and normal shutdown use `close_checked`, so a final
storage failure is visible and produces a failing process status.

- `.tables` calls `Connection::table_names`.
- `.schema NAME` calls `Connection::schema`; `.schema` alone lists every table.
- `.read FILE.sql` executes a comment-aware multi-statement SQL script.
- `.ast SQL` calls `debug_ast`.
- `.plan SQL` renders the logical scan/filter/sort/limit/project plan.
- `.stats` reports logical rows and estimated storage pages.
- `.integrity` checks schemas, row keys/types, and an encode/decode round trip.
- `.pages` lists the physical page directory that would be persisted.
- `.recovery` reports whether startup selected the primary, temporary, or backup generation.
- `.save` explicitly flushes pending changes and reports write failures.
- `.dump` renders the whole database as replayable SQL.
- `.version` prints the engine version.
- `.help` prints grammar and dot commands.
- `.quit` and `.exit` close the connection.

`.read` reports batch statement numbers and whole-file parser positions. It is
not transactional: scripts should be rerunnable or take a snapshot first when
partial application is unacceptable.

`Connection::run_line` implements this dispatcher and result formatting as pure, testable logic. `src/main` feeds it from `moonbitlang/async/stdio` using `stdin.read_until("\\n")`, and closes the selected database on EOF or `.quit`.
