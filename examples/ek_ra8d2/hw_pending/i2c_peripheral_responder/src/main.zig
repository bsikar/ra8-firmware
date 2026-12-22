// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! RIIC (ra8_i2c) target/peripheral responder driven by an external controller.

const k_riic_target_baud: u32 = 115200;
const k_riic_target_channel: u8 = 1;
const k_riic_target_own_addr: u8 = 0x42;
const k_riic_target_buf_len: usize = 8;
const k_riic_target_seed_byte: u8 = 0xA5;
const k_riic_target_seed_len: u32 = 1;

const k_ra8_ok: u16 = 0;
const k_ra8_err_null_ptr: u16 = 1284;
const k_ra8_board_led1: u8 = 0;
const k_ra8_i2c_peripheral_slot_0: u8 = 0;
const k_ra8_i2c_peripheral_event_write: u8 = 1;
const k_ra8_i2c_peripheral_event_read: u8 = 2;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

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
    rx: [k_riic_target_buf_len]u8,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_io_expander_apply_project_sw4_defaults() u16 {
    const Abi = struct {
        extern fn ra8_board_io_expander_apply_project_sw4_defaults() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_io_expander_apply_project_sw4_defaults());
}
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_i2c_peripheral_attach_handler(channel: u8, func: EventFn, ctx: ?*anyopaque) callconv(.c) u16;
extern fn ra8_i2c_peripheral_init(channel: u8, cfg: *const I2cPeripheralCfg) callconv(.c) u16;
extern fn ra8_i2c_peripheral_receive(channel: u8, buf: [*]u8, capacity: u32, out_received: *u32) callconv(.c) u16;
extern fn ra8_i2c_peripheral_transmit(channel: u8, data: [*]const u8, len: u32, out_sent: *u32) callconv(.c) u16;
extern fn ra8_i2c_peripheral_dispatch(channel: u8) callconv(.c) void;
extern fn ra8_isr_globals_enable() callconv(.c) void;

const k_msg_armed = "riic-target: armed 0x42 poll-dispatch\r\n";
const k_msg_rx = "riic-target: write serviced\r\n";
const k_msg_tx = "riic-target: read serviced\r\n";

fn riicTargetPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn riicTargetOnEvent(vctx: ?*anyopaque, event: u8) callconv(.c) void {
    const ctx: *RiicTargetCtx = @ptrCast(@alignCast(vctx orelse return));
    if (event == k_ra8_i2c_peripheral_event_write) {
        var got: u32 = 0;
        _ = ra8_i2c_peripheral_receive(ctx.channel, &ctx.rx, @intCast(k_riic_target_buf_len), &got);
        if (got > 0) ctx.rx_len = got;
        _ = ra8_board_uart_console_write(k_msg_rx.ptr, k_msg_rx.len);
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        return;
    }
    if (event == k_ra8_i2c_peripheral_event_read) {
        var sent: u32 = 0;
        _ = ra8_i2c_peripheral_transmit(ctx.channel, &ctx.rx, ctx.rx_len, &sent);
        _ = ra8_board_uart_console_write(k_msg_tx.ptr, k_msg_tx.len);
        _ = ra8_board_led_toggle(k_ra8_board_led1);
    }
}

fn riicTargetSetupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) riicTargetPanicHalt();
    if (ra8_board_uart_console_init(k_riic_target_baud) != k_ra8_ok) riicTargetPanicHalt();
    if (ra8_board_io_expander_apply_project_sw4_defaults() != k_ra8_ok) riicTargetPanicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) riicTargetPanicHalt();
}

fn riicTargetArm(ctx: ?*RiicTargetCtx) u16 {
    const c = ctx orelse return k_ra8_err_null_ptr;
    const attached = ra8_i2c_peripheral_attach_handler(k_riic_target_channel, riicTargetOnEvent, c);
    if (attached != k_ra8_ok) return attached;
    const cfg = I2cPeripheralCfg{
        .own_addr_7b = k_riic_target_own_addr,
        .slot = k_ra8_i2c_peripheral_slot_0,
        .general_call = false,
        .clock_stretch = true,
        .irq_enable = false,
    };
    return ra8_i2c_peripheral_init(k_riic_target_channel, &cfg);
}

var s_ctx = RiicTargetCtx{
    .channel = k_riic_target_channel,
    .rx_len = k_riic_target_seed_len,
    .rx = .{ k_riic_target_seed_byte, 0, 0, 0, 0, 0, 0, 0 },
};

pub fn main() void {
    riicTargetSetupOrHalt();
    ra8_isr_globals_enable();

    if (riicTargetArm(&s_ctx) != k_ra8_ok) {
        riicTargetPanicHalt();
    }
    if (ra8_board_uart_console_write(k_msg_armed.ptr, k_msg_armed.len) != k_ra8_ok) {
        riicTargetPanicHalt();
    }

    while (true) {
        ra8_i2c_peripheral_dispatch(k_riic_target_channel);
    }
}
