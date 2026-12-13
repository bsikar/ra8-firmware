// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Root archive exporting all host-test mock symbols for `libra8_core_hal`.

comptime {
    _ = @import("ra8_host_asm_stub.zig");
    _ = @import("ra8_fake_irq.zig");
    _ = @import("ra8_fake_time.zig");
    _ = @import("ra8_fake_world.zig");
    _ = @import("ra8_fake_mmio.zig");
    _ = @import("ra8_fake_dma.zig");
    _ = @import("ra8_fake_xspi_flash.zig");
}
