# Benchmarks

The checked-in benchmark blocks cover three application-facing hot paths:

- lex/parse plus one-shot positional parameter binding for a complex SELECT;
- binding the same values through a reusable `PreparedStatement` scan plan;
- WHERE scan, ORDER BY and LIMIT over a 1,000-row in-memory table.

Run reproducibly with the current native release compiler:

```bash
moon bench --target native --release --deny-warn
```

CI uses `moon bench --build-only --target all` to prevent benchmark drift from
silently breaking another backend. Timing is deliberately not a CI pass/fail
threshold: shared runners are noisy, and a future regression guard should use a
dedicated stable machine and a reviewed baseline.

## Local reference run

On 2026-08-23, `moon bench --target native --release --deny-warn` on the current
Windows development machine reported:

| Workload | Mean |
|---|---:|
| one-shot bind + parse complex SELECT | 30.50 µs |
| prepared binding phase only | 1.07 µs |
| WHERE + ORDER + LIMIT over 1,000 rows | 389.14 µs |

The prepared measurement covers binding only; `execute_prepared` still parses
and type-checks the bound statement. These numbers are a reproducibility
snapshot, not a cross-machine promise.
