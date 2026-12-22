//! Paired client verifying `fw_box` Zig C ABI vectors on EK-RA8D2.

const std = @import("std");
const vectors = @import("vectors.zig");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_pair_baud: u32 = 115200;
const k_pair_period_ms: u32 = 1000;
const k_pair_banner_bytes: usize = 96;
const k_pair_dec_base: u16 = 10;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const BoxPairResult = vectors.PairResult;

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
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

export var g_ra8_box_pair_c_pass: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn appendSlice(dst: []u8, pos_in: usize, src: []const u8) usize {
    var pos = pos_in;
    for (src) |b| {
        if (pos >= dst.len) break;
        dst[pos] = b;
        pos += 1;
    }
    return pos;
}

fn appendU16(dst: []u8, pos_in: usize, value: u16) usize {
    var digits: [6]u8 = undefined;
    var count: usize = 0;
    var rem = value;
    while (true) {
        digits[count] = @as(u8, @intCast('0' + (rem % k_pair_dec_base)));
        rem /= k_pair_dec_base;
        count += 1;
        if (rem == 0 or count >= digits.len) break;
    }
    var pos = pos_in;
    while (count > 0 and pos < dst.len) {
        count -= 1;
        dst[pos] = digits[count];
        pos += 1;
    }
    return pos;
}

fn emitBanner(ok: bool, res: *const BoxPairResult) void {
    var buf: [k_pair_banner_bytes]u8 = undefined;
    var len: usize = 0;
    if (ok) {
        len = appendSlice(&buf, len, "RA8_BOX_PAIR_C PASS ");
        len = appendU16(&buf, len, res.passed);
        len = appendSlice(&buf, len, "/");
        len = appendU16(&buf, len, res.total);
        len = appendSlice(&buf, len, "\r\n");
    } else {
        const id: []const u8 = res.failed_id orelse "unknown";
        len = appendSlice(&buf, len, "RA8_BOX_PAIR_C FAIL ");
        len = appendU16(&buf, len, res.failed);
        len = appendSlice(&buf, len, "/");
        len = appendU16(&buf, len, res.total);
        len = appendSlice(&buf, len, " ");
        len = appendSlice(&buf, len, id);
        len = appendSlice(&buf, len, "\r\n");
    }
    _ = ra8_board_uart_console_write(&buf, len);
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = k_pair_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    const result = vectors.runAll();
    const ok = result.failed == 0;
    const pass_latch: *volatile u32 = &g_ra8_box_pair_c_pass;
    if (!ok) {
        pass_latch.* = 0;
        emitBanner(false, &result);
        panicHalt();
    }
    pass_latch.* = 1;
    while (true) {
        emitBanner(true, &result);
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_pair_period_ms);
    }
    panicHalt();
}
