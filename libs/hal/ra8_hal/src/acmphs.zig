//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ACMPHS (RA8FW-578). Module-stop control is reached
//! via `mstp.zig` externs.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const acmphs = @import("internal/acmphs.zig");

const tag = "ACMPHS";

const EventFn = *const fn (ctx: ?*anyopaque, channel: u8) void;

var handler: ?EventFn = null;
var handler_ctx: ?*anyopaque = null;

fn reg(channel: u8, offset: usize) *volatile u8 {
    return @ptrFromInt(acmphs.regAddr(channel, offset));
}

fn fail(err: u16, message: [:0]const u8) u16 {
    common.logError(tag, message);
    common.logErrorVal(tag, "Error", err);
    return err;
}

fn mstpEnable(channel: u8, message: [:0]const u8) u16 {
    const id = acmphs.mstpId(channel) orelse return common.ok;
    const err = common.ra8_mstp_enable(id);
    if (err != common.ok) return fail(err, message);
    return common.ok;
}

fn resetChannel(channel: u8) u16 {
    const err = mstpEnable(channel, "acmphs_init: mstp enable");
    if (err != common.ok) return err;
    reg(channel, acmphs.off_cmpctl).* = 0;
    reg(channel, acmphs.off_cmpsel0).* = 0;
    reg(channel, acmphs.off_cmpsel1).* = 0;
    reg(channel, acmphs.off_cpioc).* = 0;
    return common.ok;
}

pub fn ra8_acmphs_init() u16 {
    var ch: u8 = 0;
    while (ch < acmphs.channel_count) : (ch += 1) {
        const err = resetChannel(ch);
        if (err != common.ok) return fail(err, "acmphs_init channel reset");
    }
    common.logInfo(tag, "acmphs_init");
    return common.ok;
}

pub fn ra8_acmphs_channel_enable(channel: u8) u16 {
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    const ctl = reg(channel, acmphs.off_cmpctl);
    ctl.* = ctl.* | acmphs.mask_hcen;
    common.logInfoVal(tag, "enable channel", channel);
    return common.ok;
}

pub fn ra8_acmphs_read_output(channel: u8, out: ?*u8) u16 {
    const o = out orelse return common.nullPtr(tag, "out must not be nullptr");
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    o.* = acmphs.levelOf(reg(channel, acmphs.off_cmpmon).*);
    return common.ok;
}

pub fn ra8_acmphs_channel_init(channel: u8, cfg: ?*const acmphs.Cfg) u16 {
    const c = cfg orelse return common.nullPtr(tag, "cfg must not be nullptr");
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    const err = mstpEnable(channel, "acmphs_init: mstp");
    if (err != common.ok) return err;
    reg(channel, acmphs.off_cmpsel0).* = c.ivpsel;
    reg(channel, acmphs.off_cmpsel1).* = c.ivrefsel;
    reg(channel, acmphs.off_cmpctl).* = acmphs.packCtl(c.*);
    return common.ok;
}

pub fn ra8_acmphs_channel_deinit(channel: u8) u16 {
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    reg(channel, acmphs.off_cmpctl).* = 0;
    reg(channel, acmphs.off_cmpsel0).* = 0;
    reg(channel, acmphs.off_cmpsel1).* = 0;
    if (acmphs.mstpId(channel)) |id| _ = common.ra8_mstp_disable(id);
    return common.ok;
}

/// Minimum 200 ns input-switch settle delay (HUM Table 56.3 p 3514):
/// >= 200 nops at 1 GHz CPUCLK0.
fn waitInputSettle200ns() void {
    if (comptime builtin.cpu.arch != .thumb) return;
    var i: u32 = 0;
    while (i < 250) : (i += 1) asm volatile ("nop");
}

/// Switch comparator inputs per HUM Table 56.3 (p 3514, RA8FW-2463): disable
/// COE, clear CMPSEL0/CMPSEL1 to 0, wait >= 200 ns, program new inputs, and
/// restore COE if previously enabled.
pub fn ra8_acmphs_set_inputs(channel: u8, ivpsel: u8, ivrefsel: u8) u16 {
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    const ctl_reg = reg(channel, acmphs.off_cmpctl);
    const saved_ctl = ctl_reg.*;
    const had_coe = (saved_ctl & acmphs.mask_coe) != 0;
    if (had_coe) ctl_reg.* = saved_ctl & ~acmphs.mask_coe;
    reg(channel, acmphs.off_cmpsel0).* = 0;
    reg(channel, acmphs.off_cmpsel1).* = 0;
    waitInputSettle200ns();
    reg(channel, acmphs.off_cmpsel0).* = ivpsel;
    reg(channel, acmphs.off_cmpsel1).* = ivrefsel;
    if (had_coe) ctl_reg.* = saved_ctl;
    return common.ok;
}

pub fn ra8_acmphs_get_status(channel: u8, out_mask: ?*u8) u16 {
    const o = out_mask orelse return common.nullPtr(tag, "out_mask must not be nullptr");
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    o.* = reg(channel, acmphs.off_cmpctl).* & acmphs.ctl_mask;
    return common.ok;
}

/// ACMPHS has no peripheral-side sticky status register (comparator edge
/// interrupts latch in ICU/NVIC). Do NOT zero CMPCTL here — that would
/// disable HCEN/CEG/CDFS/COE (RA8FW-2463).
pub fn ra8_acmphs_clear_status(channel: u8) u16 {
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    return common.ok;
}

pub fn ra8_acmphs_attach_handler(fn_ptr: ?EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    handler = fn_ptr;
    handler_ctx = ctx;
    return common.ok;
}

pub fn ra8_acmphs_enter_stop(channel: u8) u16 {
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    const id = acmphs.mstpId(channel) orelse return common.ok;
    return common.ra8_mstp_disable(id);
}

pub fn ra8_acmphs_exit_stop(channel: u8) u16 {
    if (!acmphs.channelOk(channel)) return common.err_invalid_arg;
    const id = acmphs.mstpId(channel) orelse return common.ok;
    return common.ra8_mstp_enable(id);
}

/// ISR-safe: reads the handler pair once, then calls it.
pub fn ra8_acmphs_dispatch(channel: u8) void {
    if (!acmphs.channelOk(channel)) return;
    const f = handler;
    const ctx = handler_ctx;
    if (f) |call| call(ctx, channel);
}
