# port/

Adapters between the remaining third-party stack pinned in [`build.zig.zon`](../build.zig.zon)
and this firmware, plus the host POSIX adapter. Each directory is first-party code
held to the full style and safety rules.

| Port | Bridges |
|---|---|
| [`threadx/`](threadx/) | Eclipse ThreadX to the RA8 clock tree -- it retunes the kernel tick, because the vendored assembly start-up programs SysTick from a compile-time clock constant. It also binds the [`fw_os`](../libs/if/inc/fw_os.h) port contract onto ThreadX, so a portable library never names a `tx_*` symbol. |
| [`posix/`](posix/) | A root-confined hosted POSIX adapter, so host tools and unit tests drive the same filesystem interface the firmware does. |
