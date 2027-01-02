//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Hardware CRC Calculator.

const impl = @import("../internal/crc.zig");
const d_crc = @import("../direct/crc.zig");

pub const Block = impl.Block;

pub const init = d_crc.ra8_crc_init;
pub const reset = d_crc.ra8_crc_reset;
pub const compute = d_crc.ra8_crc_compute;
pub const deinit = d_crc.ra8_crc_deinit;
pub const setPoly = d_crc.ra8_crc_set_poly;
pub const getStatus = d_crc.ra8_crc_get_status;
pub const enterStop = d_crc.ra8_crc_enter_stop;
pub const exitStop = d_crc.ra8_crc_exit_stop;

pub inline fn computeSlice(data: []const u8, out_crc: *u32) u16 {
    return d_crc.ra8_crc_compute(data.ptr, @intCast(data.len), out_crc);
}
