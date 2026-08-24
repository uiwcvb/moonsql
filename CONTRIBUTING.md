# Contributing

moonsql accepts focused bug fixes, tests, documentation improvements, and
changes that preserve the pure-MoonBit/no-FFI boundary.

Before opening a change, run:

```sh
moon fmt --check
moon check --target all --deny-warn --warn-list +73
moon test --target all --deny-warn
moon info --target all
git diff --exit-code
```

New SQL behavior needs parser and executor tests. Storage changes also need a
binary round-trip test, a malformed/corrupt image test, and an update to
`docs/file-format.md`. Do not copy SQLite source or test fixtures whose license
and provenance are unclear.
