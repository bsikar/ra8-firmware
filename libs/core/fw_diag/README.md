# fw_diag

Zero-heap interactive diagnostics shell (`RA8FW-1812`) over a pluggable
`Services` vtable for USB-CDC/UART consoles (see
[`libs/README.md`](../../README.md) for build/test conventions):

- **Commands:** `ps`, `top`, `mem`, `df`, `ls`, `cat`, `ping`, `netstat`,
  `dmesg`, `reboot`, `help`.
- **Line discipline:** Bounded 160-byte line buffer, 8-entry ANSI Up/Down
  history, Backspace/DEL, Ctrl-C, Ctrl-U, CRLF dedup, quote-aware tokenizer.
- **Kernel log hook:** `dmesg` binds directly to `fw_log.RingLog` via
  `services.ringLogDmesgCallback`.
