//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB PHY + module bring-up (was ra8_usb_phy.c).

const common = @import("abi_common.zig");
const options = @import("ra8_hal_options");
const alias = @import("internal/periph_alias.zig");
const phy = @import("internal/usb_phy.zig");

const tag = "USB";
const hs_base: usize = alias.of(0x4035_1000, options.periph_ns_alias);

extern fn ra8_delay_ms(ms: u32) void;
extern fn ra8_fake_mmio_poll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool;

var s_probes: phy.ProbeState = .{};

const Io = struct {
    base: usize,

    pub fn read16(self: Io, off: usize) u16 {
        return @as(*volatile u16, @ptrFromInt(self.base + off)).*;
    }
    pub fn write16(self: Io, off: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(self.base + off)).* = val;
    }
    pub fn evalPllsta(self: Io, iter: u32, cond: bool) bool {
        const ptr: *const volatile u16 = @ptrFromInt(self.base + phy.off_pllsta);
        return common.waitEval(ptr, iter, cond);
    }
    pub fn evalSckePoll(self: Io, iter: u32, flag_set: bool) bool {
        const ptr: *const volatile u16 = @ptrFromInt(self.base + phy.off_syscfg);
        return if (common.hosted) ra8_fake_mmio_poll(ptr, iter, flag_set) else flag_set;
    }
};

const Ops = struct {
    pub fn delay1Us(_: Ops) void {
        if (!common.hosted) {
            var i: u32 = 0;
            while (i < phy.delay_1us_iters) : (i += 1) {
                asm volatile ("nop");
            }
        }
    }
    pub fn delayMs(_: Ops, ms: u32) void {
        ra8_delay_ms(ms);
    }
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn priv_usbhs_phy_bringup(reg: *volatile anyopaque) u16 {
    return phy.usbhsPhyBringup(
        Io{ .base = @intFromPtr(reg) },
        Io{ .base = hs_base },
        Ops{},
        &s_probes,
    );
}

export fn priv_usb_init_common(reg: *volatile anyopaque) void {
    phy.initCommon(Io{ .base = @intFromPtr(reg) });
}

export fn priv_usbfs_module_bringup(reg: *volatile anyopaque) u16 {
    return phy.usbfsModuleBringup(Io{ .base = @intFromPtr(reg) });
}
