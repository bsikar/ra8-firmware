//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig target model for the RA8D2 / RA8P1 firmware and host tooling
//! (RA8FW-306). Publishes board memory maps, SoC memory geometry, bus /
//! security-attribution / PPB bases, derived SYSC register addresses, and
//! canonical ELF / linker / RTOS seam symbol names.

pub const board = @import("board.zig");
pub const bus = @import("bus.zig");
pub const device = @import("device.zig");
pub const seam_symbols = @import("seam_symbols.zig");
pub const sysc = @import("sysc.zig");
