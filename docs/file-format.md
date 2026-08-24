# moonsql file format v3

The physical page size is 4096 bytes. All persisted integers are little-endian.

| Page | Contents |
|---|---|
| 0 | magic `MOONSQL1`, format version `3`, page size, page count, catalog page |
| catalog leaves | table name, column names/types, nullability/default flags, optional typed default, root page IDs |
| table leaves | sorted row ID plus length-prefixed encoded values |
| internal pages | child page IDs and separator row IDs |

Every page is sealed with a 32-bit checksum stored in its final 4 bytes: the page
payload is zero-padded to 4092 bytes, then `checksum = (checksum * 33) ^ byte` over
the first 4092 bytes, little-endian. `open` verifies the checksum of every page
before decoding, so a torn write or bit flip anywhere in the file is reported as
`storage_error` instead of silent corruption. Format version `1` files are rejected.

The v3 catalog adds one flag byte after each column type (`bit 0 = NOT NULL`,
`bit 1 = default present`, `bit 2 = UNIQUE`) followed by a normal tagged `Value` when a default is
present. Row and B+Tree pages are unchanged. The decoder accepts both v2 and v3;
v2 columns are interpreted as nullable with no default. New snapshots are always
v3, so older moonsql binaries are not claimed to read them.

Value tags are `0=null`, `1=int64`, `2=utf8 text`, `3=IEEE-754 f64`. Unused bytes
are zeroed. Every variable field is bounded by its page; rows larger than one
page's checked payload are rejected. Overflow pages are future work, not an
implicit behavior of the current format.

The durable v0.1 connection file is binary and page-aligned. Page 0 contains
`MOONSQL1`, version, page size, page count, and catalog page. Page 1 stores table
names, schemas, roots, and row counts. Table roots are leaf pages or internal pages
whose separator keys map to leaf pages. Leaves contain tagged typed rows and a
next-leaf pointer. `open` validates, checksums and decodes this representation;
`close` flushes it through the checked generation protocol.

## Recovery sidecars

Native persistence uses two sidecars next to the primary image:

- `.tmp` is a fully written and successfully decoded candidate for the newest generation.
- `.bak` is the last primary generation that was still checksum-valid before replacement.

On startup, a valid `.tmp` wins because it represents a completed candidate whose
primary replacement may have been interrupted; otherwise the primary is used,
then `.bak`. A corrupt sidecar is skipped, but if every existing candidate is
invalid `open` returns a structured storage error. Recovery is observable through
`Connection::recovery_source()` and `.recovery`, and the connection remains dirty
until a successful flush establishes the recovered image as primary.

This protocol deliberately makes no atomic-rename, fsync, WAL, or transactional
claim. Those require a stronger host filesystem boundary and remain roadmap work.
