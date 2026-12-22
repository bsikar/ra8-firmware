// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! LIN commander frame-driver HIL demo for EK-RA8D2 (SCI2 on Pmod1).

const k_lin_hil_console_baud: u32 = 115200;
const k_lin_hil_lin_baud: u32 = 19200;
const k_lin_hil_pclk_hz: u32 = 60000000;
const k_lin_hil_period_ms: u32 = 500;
const k_lin_hil_channel: u8 = 2;
const k_lin_hil_id_count: usize = 4;
const k_lin_hil_data_len: u8 = 2;
const k_lin_hil_break_len: u16 = 0x00A0;

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_pmod1_uart_txd: u16 = 2049;
const k_ra8_board_pmod1_uart_rxd: u16 = 2050;
const k_ra8_psel_sci_async: u8 = 4;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;
const k_ra8_sci_lin_role_commander: u8 = 0;
const k_ra8_sci_lin_clk_div16: u8 = 2;
const k_ra8_sci_lin_checksum_enhanced: u8 = 1;

const k_lin_hil_ids = [k_lin_hil_id_count]u8{ 0x01, 0x02, 0x11, 0x3C };
const k_lin_hil_payload = [k_lin_hil_data_len]u8{ 0xA5, 0x5A };
const k_lin_hil_banner = "lin_commander_hil: SCI2 LIN commander up\r\n";
const k_lin_hil_frame_msg = "lin_commander_hil: frame sent\r\n";
const k_lin_hil_fault_msg = "lin_commander_hil: LIN TX error\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const SciCfg = extern struct {
    baud: u32 = 0,
    data_bits: u8 = 0,
    parity: u8 = 0,
    stop_bits: u8 = 0,
    pclk_hz: u32 = 0,
};

const SciLinCfg = extern struct {
    uart: SciCfg = .{},
    role: u8 = 0,
    timer_clk: u8 = 0,
    break_field_len: u16 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
extern fn ra8_sci_lin_init(channel: u8, cfg: *const SciLinCfg) callconv(.c) u16;
extern fn ra8_sci_lin_send_header(channel: u8, id: u8) callconv(.c) u16;
extern fn ra8_sci_lin_pid(id: u8) callconv(.c) u8;
extern fn ra8_sci_lin_send_response(channel: u8, mode: u8, pid: u8, data: [*]const u8, len: u8) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn linHilPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn linHilSetupOrHalt() void {
    const bringup_cfg = BringupCfg{
        .console_baud = k_lin_hil_console_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) linHilPanicHalt();
    if (ra8_pfs_route_peripheral(k_ra8_board_pmod1_uart_txd, k_ra8_psel_sci_async, "lin.txd2") != k_ra8_ok) linHilPanicHalt();
    if (ra8_pfs_route_peripheral(k_ra8_board_pmod1_uart_rxd, k_ra8_psel_sci_async, "lin.rxd2") != k_ra8_ok) linHilPanicHalt();

    const lin_cfg = SciLinCfg{
        .uart = .{
            .baud = k_lin_hil_lin_baud,
            .data_bits = k_ra8_sci_data_8,
            .parity = k_ra8_sci_parity_none,
            .stop_bits = k_ra8_sci_stop_1,
            .pclk_hz = k_lin_hil_pclk_hz,
        },
        .role = k_ra8_sci_lin_role_commander,
        .timer_clk = k_ra8_sci_lin_clk_div16,
        .break_field_len = k_lin_hil_break_len,
    };
    if (ra8_sci_lin_init(k_lin_hil_channel, &lin_cfg) != k_ra8_ok) linHilPanicHalt();
}

fn linHilSendFrame(id: u8) u16 {
    const herr = ra8_sci_lin_send_header(k_lin_hil_channel, id);
    if (herr != k_ra8_ok) return herr;
    const pid = ra8_sci_lin_pid(id);
    return ra8_sci_lin_send_response(
        k_lin_hil_channel,
        k_ra8_sci_lin_checksum_enhanced,
        pid,
        &k_lin_hil_payload,
        k_lin_hil_data_len,
    );
}

pub fn main() void {
    linHilSetupOrHalt();
    ra8_isr_globals_enable();
    _ = ra8_board_uart_console_write(k_lin_hil_banner.ptr, k_lin_hil_banner.len);

    var idx: usize = 0;
    while (true) {
        const id = k_lin_hil_ids[idx];
        if (linHilSendFrame(id) == k_ra8_ok) {
            _ = ra8_board_uart_console_write(k_lin_hil_frame_msg.ptr, k_lin_hil_frame_msg.len);
        } else {
            _ = ra8_board_uart_console_write(k_lin_hil_fault_msg.ptr, k_lin_hil_fault_msg.len);
        }
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        idx = (idx + 1) % k_lin_hil_id_count;
        ra8_delay_ms(k_lin_hil_period_ms);
    }

    linHilPanicHalt();
}
