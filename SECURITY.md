# Security policy

moonsql 0.1.x is an educational embedded engine and must not be used for
untrusted multi-tenant workloads. It has checksummed pages and defensive image
validation, but no transactions, WAL, encryption, authentication, concurrent
writer control, atomic rename, or guaranteed crash durability.

Please report suspected parser hangs, out-of-bounds page reads, corrupt-image
crashes, or data-loss bugs privately to the repository owner before public
disclosure. Include the smallest SQL input or database image that reproduces
the issue, the MoonBit toolchain version, backend, and operating system. Never
attach real confidential database contents.
