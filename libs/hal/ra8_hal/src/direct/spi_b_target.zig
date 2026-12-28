//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_spi_b_target_init / ra8_spi_b_target_xfer (RA8FW-596).
//! The register sequences are in internal/spi_b_target.zig.

const common = @import("../hal_common.zig");
const tgt = @import("../internal/spi_b_target.zig");

const tag = "SPI_B_TGT";

const Mmio = struct {
    fn reg(ch: u8, off: usize) *volatile u32 {
        return @ptrFromInt(tgt.base0 + @as(usize, ch) * tgt.stride + off);
    }
    pub fn read32(_: Mmio, ch: u8, off: usize) u32 {
        return reg(ch, off).*;
    }
    pub fn write32(_: Mmio, ch: u8, off: usize, value: u32) void {
        reg(ch, off).* = value;
    }
};

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub fn fail(_: C, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_spi_b_target_init(channel: u8, cfg: ?*const tgt.Cfg) u16 {
    return tgt.init(Mmio{}, C{}, channel, cfg);
}

pub fn ra8_spi_b_target_xfer(channel: u8, tx: u8, rx: ?*u8) u16 {
    return tgt.xfer(Mmio{}, C{}, channel, tx, rx);
}
