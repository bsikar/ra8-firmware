//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct MMIO HAL exports for classic 8-bit SCI UART (RA4T1; `RA8FW-2683`).

const std = @import("std");
const common = @import("../hal_common.zig");
const sci_classic = @import("../internal/sci_classic.zig");
const device_map = @import("ra8_regs").device_map;

pub const Config = sci_classic.Config;
pub const DefaultHw = sci_classic.DefaultHw;
pub const defaultHw = sci_classic.defaultHw;
pub const baseAddrFor = sci_classic.baseAddrFor;
pub const computeBrr = sci_classic.computeBrr;

pub fn WithDevice(comptime dev: device_map.Ra8Device, comptime ns: bool) type {
    const is_classic = device_map.mapFor(dev).sci_kind == .sci_classic;
    return struct {
        pub const supported: bool = is_classic;

        pub fn channelAddr(channel: u8) ?usize {
            return sci_classic.baseAddrFor(dev, channel, ns);
        }

        pub fn ra8_sci_classic_init(channel: u8, cfg: ?*const Config) u16 {
            if (comptime !is_classic) return common.err_not_supported;
            const c = cfg orelse return common.err_null_ptr;
            const base = channelAddr(channel) orelse return common.err_invalid_arg;
            return sci_classic.init(common.OffsetMmio{ .base = base }, c.*);
        }

        pub fn ra8_sci_classic_write_byte(channel: u8, byte: u8) u16 {
            if (comptime !is_classic) return common.err_not_supported;
            const base = channelAddr(channel) orelse return common.err_invalid_arg;
            return sci_classic.writeByte(common.OffsetMmio{ .base = base }, byte);
        }

        pub fn ra8_sci_classic_read_byte(channel: u8, out: ?*u8) u16 {
            if (comptime !is_classic) return common.err_not_supported;
            const dst = out orelse return common.err_null_ptr;
            const base = channelAddr(channel) orelse return common.err_invalid_arg;
            return sci_classic.readByte(common.OffsetMmio{ .base = base }, dst);
        }

        pub fn ra8_sci_classic_write(channel: u8, data: ?[*]const u8, len: usize) u16 {
            if (comptime !is_classic) return common.err_not_supported;
            if (len == 0) return common.ok;
            const src = data orelse return common.err_null_ptr;
            const base = channelAddr(channel) orelse return common.err_invalid_arg;
            const hw = common.OffsetMmio{ .base = base };
            for (src[0..len]) |b| {
                const err = sci_classic.writeByte(hw, b);
                if (err != common.ok) return err;
            }
            return common.ok;
        }
    };
}

pub const default = WithDevice(sci_classic.active_device, sci_classic.periph_ns_alias);
pub const ra8_sci_classic_init = default.ra8_sci_classic_init;
pub const ra8_sci_classic_write_byte = default.ra8_sci_classic_write_byte;
pub const ra8_sci_classic_read_byte = default.ra8_sci_classic_read_byte;
pub const ra8_sci_classic_write = default.ra8_sci_classic_write;

test "direct/sci_classic binds RA4T1 sparse channels and rejects SCI_B MCUs" {
    const D2 = WithDevice(.ra8d2, false);
    const T1 = WithDevice(.ra4t1, false);
    const T1Ns = WithDevice(.ra4t1, true);

    try std.testing.expect(!D2.supported);
    try std.testing.expectEqual(common.err_not_supported, D2.ra8_sci_classic_write_byte(0, 'A'));
    try std.testing.expect(T1.supported);
    try std.testing.expectEqual(@as(?usize, 0x4011_8000), T1.channelAddr(0));
    try std.testing.expectEqual(@as(?usize, 0x4011_8900), T1.channelAddr(9));
    try std.testing.expectEqual(@as(?usize, 0x5011_8900), T1Ns.channelAddr(9));
    try std.testing.expectEqual(@as(?usize, null), T1.channelAddr(3));
    try std.testing.expectEqual(common.err_null_ptr, T1.ra8_sci_classic_init(9, null));
    try std.testing.expectEqual(common.err_null_ptr, T1.ra8_sci_classic_read_byte(9, null));
    try std.testing.expectEqual(common.err_invalid_arg, T1.ra8_sci_classic_write_byte(3, 'X'));
}
