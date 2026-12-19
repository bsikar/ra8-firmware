# `fw_diag` — Zero-Heap Interactive Diagnostics Shell (`RA8FW-1812`)

Pure freestanding-compatible Zig (`thumb-freestanding-eabihf`, Cortex-M85, zero heap, zero C) implementing an interactive USB-CDC/UART line discipline and command dispatcher over a pluggable `Services` vtable:

- Commands: `ps`, `top`, `mem`, `df`, `ls`, `cat`, `ping`, `netstat`, `dmesg`, `reboot`, `help`.
- Line discipline: bounded 160-byte line buffer, 8-entry command history (ANSI Up/Down), Backspace/DEL, Ctrl-C, Ctrl-U, CRLF deduplication, and quote-aware zero-heap tokenizer.
- `dmesg` plugs directly into `fw_log.RingLog` via `services.ringLogDmesgCallback`.
