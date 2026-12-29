// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! RIIC (ra8_i2c) target/peripheral responder driven by an external controller.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const riic_target_baud: u32 = 115200;
const riic_target_channel: u8 = 1;
const riic_target_own_addr: u8 = 0x42;
const riic_target_buf_len: usize = 8;
const riic_target_seed_byte: u8 = 0xA5;
const riic_target_seed_len: u32 = 1;

const ra8_board_led1: u8 = board.leds.led1;
const ra8_i2c_peripheral_slot_0: u8 = 0;
const ra8_i2c_peripheral_event_write: u8 = 1;
const ra8_i2c_peripheral_event_read: u8 = 2;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

const I2cPeripheralCfg = extern struct {
    own_addr_7b: u8 = 0,
    slot: u8 = 0,
    general_call: bool = false,
    clock_stretch: bool = false,
    irq_enable: bool = false,
};

const EventFn = ?*const fn (ctx: ?*anyopaque, event: u8) callconv(.c) void;

const RiicTargetCtx = struct {
    channel: u8,
    rx_len: u32,
    rx: [riic_target_buf_len]u8,
};

fn ra8_i2c_peripheral_attach_handler(channel: u8, func: EventFn, ctx: ?*anyopaque) u16 {
    return hal.abi.ra8_i2c_peripheral_attach_handler(channel, @ptrCast(func), ctx);
}
fn ra8_i2c_peripheral_init(channel: u8, cfg: *const I2cPeripheralCfg) u16 {
    return hal.abi.ra8_i2c_peripheral_init(channel, cfg);
}
fn ra8_i2c_peripheral_receive(channel: u8, buf: [*]u8, capacity: u32, out_received: *u32) u16 {
    return hal.abi.ra8_i2c_peripheral_receive(channel, @ptrCast(buf), capacity, out_received);
}
fn ra8_i2c_peripheral_transmit(channel: u8, data: [*]const u8, len: u32, out_sent: *u32) u16 {
    return hal.abi.ra8_i2c_peripheral_transmit(channel, @ptrCast(data), len, out_sent);
}
fn ra8_i2c_peripheral_dispatch(channel: u8) void {
    hal.abi.ra8_i2c_peripheral_dispatch(channel);
}

const msg_armed = "riic-target: armed 0x42 poll-dispatch\r\n";
const msg_rx = "riic-target: write serviced\r\n";
const msg_tx = "riic-target: read serviced\r\n";

fn riicTargetPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn riicTargetOnEvent(vctx: ?*anyopaque, event: u8) callconv(.c) void {
    const ctx: *RiicTargetCtx = @ptrCast(@alignCast(vctx orelse return));
    if (event == ra8_i2c_peripheral_event_write) {
        var got: u32 = 0;
        _ = ra8_i2c_peripheral_receive(ctx.channel, &ctx.rx, @intCast(riic_target_buf_len), &got);
        if (got > 0) ctx.rx_len = got;
        _ = board.console.write(msg_rx);
        _ = board.leds.toggle(ra8_board_led1);
        return;
    }
    if (event == ra8_i2c_peripheral_event_read) {
        var sent: u32 = 0;
        _ = ra8_i2c_peripheral_transmit(ctx.channel, &ctx.rx, ctx.rx_len, &sent);
        _ = board.console.write(msg_tx);
        _ = board.leds.toggle(ra8_board_led1);
    }
}

fn riicTargetSetupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != core.err.ok) riicTargetPanicHalt();
    if (board.console.init(riic_target_baud) != core.err.ok) riicTargetPanicHalt();
    if (board.io_expander.applyProjectSw4Defaults() != core.err.ok) riicTargetPanicHalt();
    if (board.leds.init(ra8_board_led1) != core.err.ok) riicTargetPanicHalt();
}

fn riicTargetArm(ctx: ?*RiicTargetCtx) u16 {
    const c = ctx orelse return core.err.null_ptr;
    const attached = ra8_i2c_peripheral_attach_handler(riic_target_channel, riicTargetOnEvent, c);
    if (attached != core.err.ok) return attached;
    const cfg = I2cPeripheralCfg{
        .own_addr_7b = riic_target_own_addr,
        .slot = ra8_i2c_peripheral_slot_0,
        .general_call = false,
        .clock_stretch = true,
        .irq_enable = false,
    };
    return ra8_i2c_peripheral_init(riic_target_channel, &cfg);
}

var ctx_state = RiicTargetCtx{
    .channel = riic_target_channel,
    .rx_len = riic_target_seed_len,
    .rx = .{ riic_target_seed_byte, 0, 0, 0, 0, 0, 0, 0 },
};

pub fn main() void {
    riicTargetSetupOrHalt();
    hal.isr.enableGlobals();

    if (riicTargetArm(&ctx_state) != core.err.ok) {
        riicTargetPanicHalt();
    }
    if (board.console.write(msg_armed) != core.err.ok) {
        riicTargetPanicHalt();
    }

    while (true) {
        ra8_i2c_peripheral_dispatch(riic_target_channel);
    }
}
