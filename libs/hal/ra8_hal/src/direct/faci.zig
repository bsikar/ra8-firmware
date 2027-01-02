//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct MMIO HAL exports for FACI Code/Data Flash (RA8E1, RA4T1; `RA8FW-2683`).

const std = @import("std");
const common = @import("../hal_common.zig");
const faci = @import("../internal/faci.zig");
const device_map = @import("ra8_regs").device_map;

pub const Mode = faci.Mode;
pub const DefaultHw = faci.DefaultHw;
pub const defaultHw = faci.defaultHw;
pub const baseAddrFor = faci.baseAddrFor;
pub const cmdAddrFor = faci.cmdAddrFor;

pub fn WithDevice(comptime dev: device_map.Ra8Device, comptime ns: bool) type {
    const reg_base = faci.baseAddrFor(dev, ns);
    const cmd_base = faci.cmdAddrFor(dev, ns);
    return struct {
        pub const supported: bool = (reg_base != null and cmd_base != null);
        pub const reg_addr: ?usize = reg_base;
        pub const cmd_addr: ?usize = cmd_base;

        fn hw() faci.MmioHw(reg_base orelse 0, cmd_base orelse 0) {
            return .{};
        }

        pub fn ra8_faci_check_errors() u16 {
            if (comptime !supported) return common.err_not_supported;
            return faci.checkErrors(hw());
        }

        pub fn ra8_faci_status_clear() u16 {
            if (comptime !supported) return common.err_not_supported;
            return faci.statusClear(hw());
        }

        pub fn ra8_faci_forced_stop() u16 {
            if (comptime !supported) return common.err_not_supported;
            return faci.forcedStop(hw());
        }

        pub fn ra8_faci_enter_pe_mode(mode: Mode) u16 {
            if (comptime !supported) return common.err_not_supported;
            return faci.enterPeMode(hw(), mode);
        }

        pub fn ra8_faci_exit_pe_mode() u16 {
            if (comptime !supported) return common.err_not_supported;
            return faci.exitPeMode(hw());
        }

        pub fn ra8_faci_erase_block(block_addr: u32) u16 {
            if (comptime !supported) return common.err_not_supported;
            return faci.eraseBlock(hw(), block_addr);
        }

        pub fn ra8_faci_program_halfwords(addr: u32, data: ?[*]const u16, count: usize) u16 {
            if (comptime !supported) return common.err_not_supported;
            const ptr = data orelse return common.err_null_ptr;
            return faci.programHalfwords(hw(), addr, ptr[0..count]);
        }

        pub fn ra8_faci_blank_check(start_addr: u32, end_addr: u32, out_blank: ?*bool) u16 {
            if (comptime !supported) return common.err_not_supported;
            const out = out_blank orelse return common.err_null_ptr;
            return faci.blankCheck(hw(), start_addr, end_addr, out);
        }
    };
}

pub const default = WithDevice(faci.active_device, faci.periph_ns_alias);
pub const ra8_faci_check_errors = default.ra8_faci_check_errors;
pub const ra8_faci_status_clear = default.ra8_faci_status_clear;
pub const ra8_faci_forced_stop = default.ra8_faci_forced_stop;
pub const ra8_faci_enter_pe_mode = default.ra8_faci_enter_pe_mode;
pub const ra8_faci_exit_pe_mode = default.ra8_faci_exit_pe_mode;
pub const ra8_faci_erase_block = default.ra8_faci_erase_block;
pub const ra8_faci_program_halfwords = default.ra8_faci_program_halfwords;
pub const ra8_faci_blank_check = default.ra8_faci_blank_check;

test "direct/faci resolves addresses per MCU and returns not_supported on MRAM parts" {
    const D2 = WithDevice(.ra8d2, false);
    const E1 = WithDevice(.ra8e1, false);
    const E1Ns = WithDevice(.ra8e1, true);
    const T1 = WithDevice(.ra4t1, false);

    try std.testing.expect(!D2.supported);
    try std.testing.expectEqual(common.err_not_supported, D2.ra8_faci_check_errors());
    try std.testing.expectEqual(@as(?usize, 0x4011_E000), E1.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x4010_0000), E1.cmd_addr);
    try std.testing.expectEqual(@as(?usize, 0x5011_E000), E1Ns.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x407F_E000), T1.reg_addr);
    try std.testing.expectEqual(@as(?usize, 0x407E_0000), T1.cmd_addr);
    try std.testing.expectEqual(common.err_null_ptr, T1.ra8_faci_program_halfwords(0, null, 1));
    try std.testing.expectEqual(common.err_null_ptr, T1.ra8_faci_blank_check(0, 4, null));
}
