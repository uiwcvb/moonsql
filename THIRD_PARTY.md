# Third-party and provenance notice

moonsql is an original implementation. It does not contain SQLite source code,
generated SQLite parser tables, or SQLite test fixtures.

Runtime dependencies are declared in `moon.mod`: `moonbitlang/x` supplies the
native filesystem adapter and `moonbitlang/async` supplies native standard IO.
Both are distributed under their own upstream licenses. The SQL examples and
binary corruption fixtures in this repository were written specifically for
moonsql and contain no user data.

Project categories in `docs/comparison.md` are scope references only. No source
or fixtures from another SQL project are included.
