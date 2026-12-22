# fw_rpc

Freestanding zero-heap RPC core shared by firmware and host tools: frame
header, comptime struct codec, polled request/response/event sessions, and
transport-agnostic links (loopback, message queue, and dual-core shared-memory
rings). Message sets and OS/wire transports live with their owners. See
[`libs/README.md`](../README.md) for build/test conventions.

## Frame & Comptime Payload Codec

Little-endian 6-byte header (`length: u32` payload bytes, `kind: u16`)
followed by `length` canonical payload bytes (no padding):

- Integers (8/16/32/64-bit LE), explicit-tag enums, length-prefixed slices
  (`u32` len + bytes, bounded by `pub const max_len`), and explicit-tag unions
  (`union(enum(u8))`).
- Decoded slices borrow directly from the input buffer (zero copy).
- Refusals: `NoSpace`, `Oversize` (checked from header length alone),
  `Truncated`, `BadTag`, `Trailing`. Failed encodes leave output untouched.

## Envelope Kinds & Handshake (`rpc.Kind`, `rpc.Code`)

| Kind | Name | Payload |
|-----:|------|---------|
| 1 | `hello` | `magic: u32` (`0x52384152` / `"RA8R"`), `version: u16` (`1`), `caps: u32` |
| 2 | `request` | `id: u32`, `method: u16`, `args: []const u8` |
| 3 | `response` | `id: u32`, `result`: tag `0=ok` bytes or `1=err` `u16` |
| 4 | `event` | `topic: u16`, `payload: []const u8` |
| 5 | `fault` | `code: u16`, `version: u16` |

Pinned refusal codes (`rpc.Code`): `1=unknown_method`, `2=bad_args`,
`3=failed`, `4=version_mismatch`, `5=bad_magic`, `6=not_ready` (handler errors
start at `0x0100`). Clients greet first; mismatched peers emit `fault` and
return `VersionMismatch`/`BadMagic` on both ends.

## Session API

Polled, non-blocking, zero-callback: `rpc.Client(max_inflight, max_body)`
tracks pending requests in a fixed waiter table (`TableFull`, `UnknownId`),
and `rpc.Server(Context, max_body, handlers)` dispatches comptime handler
tables and emits ordered `event` frames.

## Transports

A transport injects a 3-function vtable (`send`, `receive`, `poll`):

- **`rpc.Loopback`:** Dual caller-owned byte rings for host tests.
- **`rpc.QueueTransport`:** Byte stream over fixed-size messages (`used: u16`
  LE + bytes, zero-padded) via an OS-agnostic `rpc.Queue` vtable (`send`,
  `receive`, `waiting`, `free`). All-or-nothing writes; `BadMessage`/`LinkDown`
  stick until `reset()`.
- **`rpc.RingTransport`:** Dual-core shared-memory SPSC rings with cache-line
  separated header (`magic=0x42384152` `"RA8B"` @0, `version=1` @4,
  `capacity` @8, `head` @32, `tail` @64, `data` @96) and an injected
  `rpc.Signal` vtable (`barrier`, `notify`). Ordering: write copies data ->
  `barrier` -> publishes `head` -> `notify`; read reads `head` -> `barrier` ->
  copies data -> `barrier` -> publishes `tail`. Header validated on every use;
  `BadMessage` sticks until reset.

## Link Reset Protocol

Sticky transport failures or session `Oversize` require stopping both sides,
flushing queues (`QueueTransport.reset()`) or rewriting both ring headers on
the formatting core before calling `RingTransport.reset()`, re-initializing
`Client`/`Server`, failing in-flight waiters, and re-running the handshake.

## Tests

Host tests cover codec/frame/envelope refusals, hand-authored hex golden
fixtures (`tests/fixtures/`), loopback/queue/ring sessions, and seeded +
`--fuzz` decoder/transport property suites.
