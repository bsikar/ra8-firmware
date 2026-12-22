//! External SDRAM bring-up + 64 KB write/read benchmark on EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_sdram_base_addr: usize = 0x68000000;

const k_sdram_demo_baud: u32 = 115200;
const k_sdram_demo_period_ms: u32 = 1000;
const k_sdram_demo_block_bytes: u32 = 65536;
const k_sdram_demo_block_words: u32 = 16384;
const k_sdram_demo_us_per_ms: u32 = 1000;
const k_sdram_demo_pattern_seed: u32 = 0xC0FFEE00;

const SdramDiag = struct { count: u32 = 0, first_idx: u32 = 0, expected: u32 = 0, got: u32 = 0 };
const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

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
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_sdramc_init() callconv(.c) u16;
extern fn ra8_time_ms() callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

const k_pass_msg = "sdram: bench OK\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = k_sdram_demo_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_sdramc_init() != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
}

fn mbps(bytes: u32, ms: u32) u32 {
    const ms_clamped = if (ms == 0) 1 else ms;
    return bytes / (ms_clamped * k_sdram_demo_us_per_ms);
}

fn writePass(base: u32) u32 {
    const mem: [*]volatile u32 = @ptrFromInt(k_ra8_sdram_base_addr);
    const start_ms = ra8_time_ms();
    var i: u32 = 0;
    while (i < k_sdram_demo_block_words) : (i += 1) {
        mem[i] = base +% i;
    }
    return ra8_time_ms() -% start_ms;
}

fn readCheck(base: u32, elapsed: *u32, diag: *SdramDiag) bool {
    const mem: [*]const volatile u32 = @ptrFromInt(k_ra8_sdram_base_addr);
    const start_ms = ra8_time_ms();
    diag.count = 0;
    var i: u32 = 0;
    while (i < k_sdram_demo_block_words) : (i += 1) {
        const got = mem[i];
        const exp = base +% i;
        if (got != exp) {
            if (diag.count == 0) {
                diag.first_idx = i;
                diag.expected = exp;
                diag.got = got;
            }
            diag.count += 1;
        }
    }
    elapsed.* = ra8_time_ms() -% start_ms;
    return diag.count == 0;
}

fn appendStr(buf: []u8, off_in: usize, s: []const u8) usize {
    var off = off_in;
    for (s) |b| {
        buf[off] = b;
        off += 1;
    }
    return off;
}

fn appendHex(buf: []u8, off: usize, v: u32) usize {
    var i: u8 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        const nyb: u8 = @intCast((v >> shift) & 0x0F);
        buf[off + i] = if (nyb < 10) ('0' + nyb) else ('a' + nyb - 10);
    }
    return off + 8;
}

fn appendDec(buf: []u8, off: usize, v: u32) usize {
    if (v == 0) {
        buf[off] = '0';
        return off + 1;
    }
    var tmp: [10]u8 = undefined;
    var n: usize = 0;
    var r = v;
    while (r > 0 and n < 10) {
        tmp[n] = @as(u8, @intCast('0' + (r % 10)));
        r /= 10;
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) buf[off + i] = tmp[n - 1 - i];
    return off + n;
}

fn formatLine(out: []u8, w_mbps: u32, r_mbps: u32) usize {
    var off: usize = 0;
    off = appendStr(out, off, "sdram: w=");
    off = appendDec(out, off, w_mbps);
    off = appendStr(out, off, " MB/s r=");
    off = appendDec(out, off, r_mbps);
    off = appendStr(out, off, " MB/s\r\n");
    return off;
}

fn formatFail(out: []u8, diag: *const SdramDiag) usize {
    var off: usize = 0;
    off = appendStr(out, off, "sdram: FAIL idx=");
    off = appendDec(out, off, diag.first_idx);
    off = appendStr(out, off, " exp=");
    off = appendHex(out, off, diag.expected);
    off = appendStr(out, off, " got=");
    off = appendHex(out, off, diag.got);
    off = appendStr(out, off, " n=");
    off = appendDec(out, off, diag.count);
    off = appendStr(out, off, "\r\n");
    return off;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    var base: u32 = k_sdram_demo_pattern_seed;
    while (true) {
        const w_ms = writePass(base);
        var r_ms: u32 = 0;
        var diag = SdramDiag{};
        const match = readCheck(base, &r_ms, &diag);
        const w_mbps = mbps(k_sdram_demo_block_bytes, w_ms);
        const r_mbps = mbps(k_sdram_demo_block_bytes, r_ms);
        var out: [64]u8 = @splat(0);
        const off = formatLine(&out, w_mbps, r_mbps);
        if (!match) {
            _ = ra8_board_led_on(k_ra8_board_led2);
            var fail: [96]u8 = @splat(0);
            const fail_off = formatFail(&fail, &diag);
            _ = ra8_board_uart_console_write(&fail, fail_off);
        }
        if (ra8_board_uart_console_write(&out, off) != k_ra8_ok) break;
        if (match) _ = ra8_board_uart_console_write(k_pass_msg.ptr, k_pass_msg.len);
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        base +%= 1;
        ra8_delay_ms(k_sdram_demo_period_ms);
    }
    panicHalt();
}
