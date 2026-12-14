# Architectural Decision Records

This directory captures the major architectural decisions made in
`ra8-firmware`. Each ADR is a short, immutable document that records:

* **Status** -- Proposed / Accepted / Superseded.
* **Context** -- the forces that made the decision necessary.
* **Decision** -- what was actually chosen.
* **Consequences** -- the trade-offs the decision locks in.

ADRs are numbered sequentially (continuing from archived ADRs `0001`--`0022`)
and are never deleted. A decision that is later overturned is recorded by
adding a new ADR with status `Supersedes ADR-NNNN`.

## Index

| ID | Title | Status |
|---|---|---|
| [0023](./0023-first-party-zig-module-boundary.md) | Direct Zig `@import` boundary for first-party libraries (`RA8FW-1516`) | Accepted |
| [0024](./0024-retire-non-zig-first-party-consumers.md) | Retire non-Zig first-party consumers: Rust, Go, and Objective-C (`RA8FW-1517`) | Accepted |
| [0025](./0025-prune-unsupported-and-duplicate-examples.md) | Prune `_unsupported` and duplicate examples before Zig porting (`RA8FW-1518`) | Accepted |
| [0026](./0026-permanent-non-zig-allowlist-policy.md) | Permanent non-Zig file allowlist policy (`RA8FW-1519`) | Accepted |
| [0027](./0027-portable-libraries-fw-prefix.md) | Portable library `fw_` prefix and in-tree boundary (`RA8FW-974`) | Accepted |
