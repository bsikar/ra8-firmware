# Zig `callconv(.c)` ABI Representation Contract

## Scope

This contract governs the minimal hardware, linker, ISR, and ARMv8-M TrustZone
CMSE Non-Secure Callable (NSC) `callconv(.c)` boundaries in the 100% Zig
firmware tree (`build.zig` + `build.zig.zon`, 0 `.c`/`.h` files, zero C-ABI
static library archives).

Internal Zig packages compose exclusively via direct `@import` with native Zig
slices, error unions, and optionals. `export fn ... callconv(.c)` is restricted
strictly to:

- Cortex-M vector table entries (`Reset_Handler`, exception/ISR handlers,
  `ra8_exception_report*`).
- Linker-script boundary symbols and compiler-required freestanding runtime
  intrinsics (`memcpy`, `memmove`, `memset`, `memcmp`, `__aeabi_*`).
- ARMv8-M TrustZone CMSE NSC `sg` gateway veneers in `libs/security/ra8_nsc`.

## Error and Output Contract

Every fallible exported function returns `ra8_err_t`
(`libs/core/fw_core/src/internal/err.zig`), where `k_ra8_ok` is the sole success
value. An export may return `void` only when it has no input validation,
capacity dependency, external I/O, or observable failure mode. There is no
ABI-visible `errno` or thread-local error global.

### Mapping Zig Errors to `ra8_err_t`

| Failure class | Public result | Retry rule |
|---|---|---|
| Required pointer absent | `k_ra8_err_null_ptr` | Caller must fix arguments. |
| Invalid length, capacity, or alignment | `k_ra8_err_invalid_size` | Caller must fix arguments. |
| Malformed or inconsistent input | `k_ra8_err_invalid_arg` | Caller must fix arguments. |
| Unsupported feature or config | `k_ra8_err_not_supported` | Requires different build/capability. |
| Fixed pool or workspace exhausted | `k_ra8_err_no_mem` | Retry after releasing capacity. |
| Busy / empty / nonblocking | `k_ra8_err_busy`, `k_ra8_err_no_data`, `k_ra8_err_would_block` | Retry after external condition changes. |
| Device not ready / timeout | `k_ra8_err_hw_not_ready`, `k_ra8_err_timeout`, `k_ra8_err_hw_timeout` | Stated per API. |
| Reviewed internal error with no match | `k_ra8_fail` | Non-retryable unless documented. |

### Validation Precedence and No-Write Default

Validate the full argument tuple before executing or publishing outputs:

1. Required output pointers (null -> `k_ra8_err_null_ptr`).
2. Other required pointers.
3. Length, capacity, alignment, and range bounds.
4. Cross-argument semantic checks.
5. Run implementation and write outputs only on success.

Under the default transactional rule, non-success leaves caller outputs
unmodified. Any partial-result exception must document exact valid prefix
semantics. For ordinary input byte spans, `(null, 0)` is an empty span and
never dereferenced, while `(null, >0)` returns `k_ra8_err_null_ptr`.

### No-Panic Adapter Boundary

Exported adapters never use `unreachable`, unchecked casts, or escaping `try`
to handle caller errors or recoverable failures; exhaustively map closed
internal error sets instead:

```zig
const result = implementation.read(input) catch |err| switch (err) {
    error.OutOfMemory => return err_mod.k_ra8_err_no_mem,
    error.InvalidInput => return err_mod.k_ra8_err_invalid_arg,
    error.NotReady => return err_mod.k_ra8_err_hw_not_ready,
};
out.* = result;
return err_mod.k_ra8_ok;
```

Unrecoverable internal invariant violations follow `ra8_fatal_error()` and are
never masked as `k_ra8_fail`.

## Ownership, Buffers, Handles, and Callbacks

- **Borrowed input:** Valid for the call duration only; never retained.
- **Copied input:** Library copies required bytes before returning success.
- **Caller-owned output:** Caller supplies destination storage; written only on
  success.
- **Opaque handles:** Published behind opaque pointers (`?*OpaqueHandle`) via
  `create`/`destroy` (or `init`/`deinit` when caller owns a fixed, asserted
  `extern struct` storage layout). `destroy` clears the caller's pointer to
  null on success.
- **Callbacks:** Prohibited by default; permitted only through explicit
  register/unregister APIs taking a fixed `callconv(.c)` function pointer plus
  `?*anyopaque` context, running in task/caller context only (never from an ISR
  or while holding locks).

## Calling Context, ISR, and Memory Ordering

Document every `callconv(.c)` export's execution context (default:
`task-only-non-reentrant`):

| Policy | Permitted caller | Required contract |
|---|---|---|
| `boot-only` | Single-threaded init with relevant IRQs masked | Name boot phase and masking precondition. |
| `task-only-non-reentrant` | One ordinary main-loop or RTOS task caller | State owning caller or external serialization. |
| `task-only-reentrancy-guarded` | One ordinary caller with guarded sync callback | Name guard and rejection result. |
| `task-safe-reentrant` | Concurrent task callers (not ISR-safe) | Name lock owner and protected state. |
| `isr-safe` | Documented task + ISR callers | Bounded work, latency budget, no locks/alloc/sleep/blocking callees. |
| `serialized-test-control` | Single host test harness caller | Never production or ISR code. |

Where task and ISR contexts share state, use either an IRQ-masked critical
section or naturally aligned atomics with explicit memory orderings (`.release`
on publish, `.acquire` on observe, `.acq_rel` on RMW; `.monotonic` only with
documented justification). Never mix atomic, non-atomic, and `volatile` accesses
on the same location; reserve `volatile` strictly for MMIO registers.

## Representation Rules

- **Scalars:** Only fixed-width integers (`u8`, `u16`, `u32`, `u64`, `i8`,
  `i16`, `i32`, `i64`). Use `u8` (`0` or `1`, validated at the boundary) for
  booleans. Never expose `usize`, `isize`, `bool`, or floats across a target-
  neutral ABI aggregate.
- **Enums:** Always carry an explicit unsigned integer tag (`enum(u8)`,
  `enum(u16)`, `enum(u32)`) and explicit enumerator values.
- **Aggregates:** Use `extern struct` / `extern union` (with explicit
  discriminator for unions) and explicit named `reserved*: u8` padding fields.
  No `packed struct`, implicit padding, or pointer fields in ABI aggregates.
- **Pointers & byte order:** Pointers appear only as function parameters (never
  as struct fields or direct returns). `callconv(.c)` values are host-native
  endian; convert wire and MMIO byte order explicitly at the boundary.
- **Versioning:** Exported symbols, enum values, and aggregate layouts are
  versioned by introducing a new named type/entrypoint rather than mutating
  reserved padding in place.

## Required Compile-Time Evidence

Every `callconv(.c)` enum and `extern struct` must assert its size, alignment,
and every field offset with literal constants in a `comptime` block compiled on
both host and RA8 targets:

```zig
const SampleConfig = extern struct {
    count: u32,
    mode: u16,
    enabled: u8,
    reserved0: u8,
};

comptime {
    if (@sizeOf(SampleConfig) != 8) @compileError("ABI structure size");
    if (@alignOf(SampleConfig) != 4) @compileError("ABI structure alignment");
    if (@offsetOf(SampleConfig, "count") != 0) @compileError("ABI count offset");
    if (@offsetOf(SampleConfig, "mode") != 4) @compileError("ABI mode offset");
    if (@offsetOf(SampleConfig, "enabled") != 6) @compileError("ABI enabled offset");
    if (@offsetOf(SampleConfig, "reserved0") != 7) @compileError("ABI reserved offset");
}
```
