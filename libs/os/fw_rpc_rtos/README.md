# fw_rpc_rtos

RTOS message-queue binding implementing `fw_rpc.Queue` for
`rpc.QueueTransport`, isolating RTOS queue calls out of `fw_rpc` (see
[`libs/README.md`](../../README.md) and [`bsikar/fw-rpc`](https://github.com/bsikar/fw-rpc)).

## Resident vs Loadable Module Sides

`RtosQueue(api)` parameterizes over an `rpc_rtos.Api` comptime value:

- **Resident image (`src/kernel.zig`):** Binds non-blocking (`NO_WAIT`) queue
  send, receive, and info-get services.
- **Loadable module (`rpc_rtos.module.api`):** Routes send (`43`), receive
  (`42`), and info-get (`38`) through a caller-supplied `module.QueueRef`
  kernel-call dispatcher without reading module globals.

## Error Semantics & Caller Rules

| RTOS status | On `send` | On `receive` |
|---|---|---|
| Success | Sent | One message |
| Queue full | `QueueFull` | Fails closed (`QueueDown`) |
| Queue empty | Fails closed (`QueueDown`) | No message |
| Any other status | Fails closed (`QueueDown`) | Fails closed (`QueueDown`) |

- **Sticky latch:** `QueueDown` stores the failing status in `failure` and
  refuses all subsequent calls until both sides stop, flush/recreate queues,
  call `clear()`, and perform the `fw_rpc` link reset.
- **Caller invariants:** One sender per queue; message size must be a multiple
  of 4 in `4..64` bytes matching the underlying queue (2 bytes carry the
  `QueueTransport` length prefix); the queue must outlive the binding.
