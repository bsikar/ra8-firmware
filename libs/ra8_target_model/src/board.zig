//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Board physical memory maps for EK-RA8D2 and RA8P1, matching
//! `libs/ra8_board_ek_ra8d2/inc/ra8_board_memmap.h` and
//! `libs/ra8_board_ra8p1/inc/ra8_board_memmap.h`.

/// A physical or aliased memory region declared by a board linker script.
pub const Region = struct {
    base: u32,
    size: u32,

    /// Exclusive end address of the region.
    pub fn end(self: Region) u64 {
        return @as(u64, self.base) + self.size;
    }
};

/// Linker-script memory regions for an RA8 board.
pub const BoardMemmap = struct {
    mram: Region,
    ofs_cfg: Region,
    ofs_otp: Region,
    itcm: Region,
    dtcm: Region,
    sram: Region,
    noinit: Region,
    sdram: Region,
    ns_mram: Region,
    ns_sram: Region,
};

/// Renesas EK-RA8D2 v1 evaluation kit memory map.
pub const ek_ra8d2 = BoardMemmap{
    .mram = .{ .base = 0x0200_0000, .size = 0x0010_0000 },
    .ofs_cfg = .{ .base = 0x02C9_F000, .size = 0x0000_0800 },
    .ofs_otp = .{ .base = 0x02E0_7000, .size = 0x0001_1000 },
    .itcm = .{ .base = 0x0000_0000, .size = 0x0001_0000 },
    .dtcm = .{ .base = 0x2000_0000, .size = 0x0001_0000 },
    .sram = .{ .base = 0x2200_0000, .size = 0x000F_FF00 },
    .noinit = .{ .base = 0x220F_FF00, .size = 0x0000_0100 },
    .sdram = .{ .base = 0x6800_0000, .size = 0x0400_0000 },
    .ns_mram = .{ .base = 0x1208_0000, .size = 0x0008_0000 },
    .ns_sram = .{ .base = 0x3210_0000, .size = 0x000A_0000 },
};

/// Renesas RA8P1 (R7KA8P1KFLCAC) target board memory map.
pub const ra8p1 = BoardMemmap{
    .mram = .{ .base = 0x0200_0000, .size = 0x0010_0000 },
    .ofs_cfg = .{ .base = 0x02C9_F000, .size = 0x0000_0800 },
    .ofs_otp = .{ .base = 0x02E0_7000, .size = 0x0001_1000 },
    .itcm = .{ .base = 0x0000_0000, .size = 0x0001_0000 },
    .dtcm = .{ .base = 0x2000_0000, .size = 0x0001_0000 },
    .sram = .{ .base = 0x2200_0000, .size = 0x000F_FF00 },
    .noinit = .{ .base = 0x220F_FF00, .size = 0x0000_0100 },
    .sdram = .{ .base = 0x6800_0000, .size = 0x0400_0000 },
    .ns_mram = .{ .base = 0x1208_0000, .size = 0x0008_0000 },
    .ns_sram = .{ .base = 0x3210_0000, .size = 0x000A_0000 },
};
