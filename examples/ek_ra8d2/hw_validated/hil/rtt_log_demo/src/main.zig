//! Minimal SEGGER RTT logging demo for EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_rtt_demo_period_ms: u32 = 1000;
const k_rtt_up_buf_bytes: usize = 1024;
const k_rtt_down_buf_bytes: usize = 32;
const k_rtt_decimal_base: u32 = 10;
const k_rtt_max_digits: usize = 10;
const k_rtt_msg_buf_bytes: usize = 32;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const RttBuf = extern struct { name: ?[*:0]const u8 = null, buf: ?[*]u8 = null, size: u32 = 0, wr_off: u32 = 0, rd_off: u32 = 0, flags: u32 = 0 };
const RttCb = extern struct { id: [16]u8 = @splat(0), max_up: u32 = 0, max_down: u32 = 0, up: [1]RttBuf = @splat(.{}), down: [1]RttBuf = @splat(.{}) };

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

export var s_rtt_up_buf: [k_rtt_up_buf_bytes]u8 = undefined;
var s_rtt_down_buf: [k_rtt_down_buf_bytes]u8 = undefined;
export var s_rtt_cb: RttCb = .{};

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn rttInit() void {
    const k_magic = [11]u8{ 'S', 'E', 'G', 'G', 'E', 'R', ' ', 'R', 'T', 'T', 0 };
    for (k_magic, 0..) |b, i| s_rtt_cb.id[i] = b;
    s_rtt_cb.max_up = 1;
    s_rtt_cb.max_down = 1;
    s_rtt_cb.up[0] = .{ .name = "Terminal", .buf = &s_rtt_up_buf, .size = k_rtt_up_buf_bytes, .wr_off = 0, .rd_off = 0, .flags = 0 };
    s_rtt_cb.down[0] = .{ .name = "Terminal", .buf = &s_rtt_down_buf, .size = k_rtt_down_buf_bytes, .wr_off = 0, .rd_off = 0, .flags = 0 };
}

fn rttWrite(data: []const u8) u16 {
    if (data.len == 0) return k_ra8_ok;
    const up = &s_rtt_cb.up[0];
    const rd_ptr: *const volatile u32 = &up.rd_off;
    const wr_ptr: *volatile u32 = &up.wr_off;
    for (data) |b| {
        var next = wr_ptr.* + 1;
        if (next == up.size) next = 0;
        if (next == rd_ptr.*) break;
        s_rtt_up_buf[wr_ptr.*] = b;
        wr_ptr.* = next;
    }
    return k_ra8_ok;
}

fn formatLine(counter: u32, buf: []u8) usize {
    const prefix = "rtt_log_demo: ";
    var n: usize = 0;
    for (prefix) |ch| {
        buf[n] = ch;
        n += 1;
    }
    var dig: [k_rtt_max_digits]u8 = undefined;
    var d: usize = 0;
    var tmp = counter;
    while (true) {
        dig[d] = @as(u8, @intCast('0' + (tmp % k_rtt_decimal_base)));
        d += 1;
        tmp /= k_rtt_decimal_base;
        if (tmp == 0 or d >= k_rtt_max_digits) break;
    }
    while (d > 0) {
        d -= 1;
        buf[n] = dig[d];
        n += 1;
    }
    buf[n] = '\r';
    n += 1;
    buf[n] = '\n';
    n += 1;
    return n;
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    rttInit();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    var counter: u32 = 0;
    while (true) {
        var buf: [k_rtt_msg_buf_bytes]u8 = undefined;
        const n = formatLine(counter, &buf);
        if (rttWrite(buf[0..n]) != k_ra8_ok) break;
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        counter += 1;
        ra8_delay_ms(k_rtt_demo_period_ms);
    }
    panicHalt();
}
