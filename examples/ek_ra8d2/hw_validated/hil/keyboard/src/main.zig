//! On-silicon HIL for the on-screen keyboard widget `fw_keyboard`.

const k_ra8_ok: u16 = 0;
const k_ra8_kbd_no_hit: u8 = 255;
const k_ra8_kbd_key_char: u8 = 0;
const k_ra8_kbd_key_space: u8 = 1;
const k_ra8_kbd_key_enter: u8 = 3;
const k_ra8_kbd_key_shift: u8 = 4;
const k_ra8_kbd_key_layer: u8 = 5;

const k_kb_uart_baud: u32 = 115200;
const k_kb_frame_x: i32 = 0;
const k_kb_frame_y: i32 = 600;
const k_kb_frame_w: i32 = 1024;
const k_kb_frame_h: i32 = 360;
const k_kb_half: i32 = 2;
const k_kb_dec_ten: u32 = 10;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const UiRect = extern struct { x: i32 = 0, y: i32 = 0, w: i32 = 0, h: i32 = 0 };
const KbdKey = extern struct { rect: UiRect = .{}, ch_lower: u8 = 0, ch_upper: u8 = 0, kind: u8 = 0, aux: u8 = 0 };
const KbdLayout = extern struct { keys: [40]KbdKey = @splat(.{}), count: u8 = 0, shift: bool = false, layer: u8 = 0, frame: UiRect = .{} };
const KbdText = extern struct { buf: [64]u8 = @splat(0), len: u8 = 0, committed: bool = false };

comptime {
    if (@sizeOf(KbdLayout) != 820) @compileError("KbdLayout size mismatch");
    if (@sizeOf(KbdText) != 66) @compileError("KbdText size mismatch");
}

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
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_kbd_layout_init(kb: *KbdLayout, frame: *const UiRect) callconv(.c) u16;
extern fn ra8_kbd_hit(kb: *const KbdLayout, px: i32, py: i32) callconv(.c) u8;
extern fn ra8_kbd_text_init(t: *KbdText) callconv(.c) u16;
extern fn ra8_kbd_apply(t: *KbdText, kb: *KbdLayout, key_idx: u8) callconv(.c) u16;

var s_kb: KbdLayout = undefined;
const k_kb_word = "hi";
const k_kb_expected = "Hi 9";
const k_msg_boot = "keyboard-hil: boot\r\n";
const k_msg_fail = "keyboard-hil: FAIL init\r\n";
const k_msg_lay = "kbd: FAIL layout\r\n";
const k_msg_miss = "kbd: FAIL mismatch\r\n";
const k_msg_pre = "kbd: q=";
const k_msg_mid = " commit=";
const k_msg_taps = " taps=";
const k_msg_ok = " PASS\r\n";

fn kbPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn kbPanicHalt(msg: []const u8) noreturn {
    kbPrint(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn kbPrintUint(value_in: u32) void {
    var value = value_in;
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[n] = '0';
        n += 1;
    }
    while (value > 0 and n < buf.len) {
        buf[n] = @as(u8, @intCast('0' + (value % k_kb_dec_ten)));
        n += 1;
        value /= k_kb_dec_ten;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) kbPrint(buf[n - 1 - i .. n - i]);
}

fn kbKeyOf(ch: u8) u8 {
    var i: u8 = 0;
    while (i < s_kb.count) : (i += 1) {
        if (s_kb.keys[i].kind == k_ra8_kbd_key_char and s_kb.keys[i].ch_lower == ch) return i;
    }
    return k_ra8_kbd_no_hit;
}

fn kbKeyOfKind(kind: u8) u8 {
    var i: u8 = 0;
    while (i < s_kb.count) : (i += 1) {
        if (s_kb.keys[i].kind == kind) return i;
    }
    return k_ra8_kbd_no_hit;
}

fn kbTap(t: *KbdText, idx: u8, taps: *u32) void {
    const r = &s_kb.keys[idx].rect;
    const cx = r.x + @divTrunc(r.w, k_kb_half);
    const cy = r.y + @divTrunc(r.h, k_kb_half);
    const hit = ra8_kbd_hit(&s_kb, cx, cy);
    _ = ra8_kbd_apply(t, &s_kb, hit);
    taps.* += 1;
}

fn kbSetupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = k_kb_uart_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) kbPanicHalt(k_msg_fail);
}

fn kbStreq(buf: []const u8, expected: []const u8) bool {
    for (expected, 0..) |ch, i| {
        if (buf[i] != ch) return false;
    }
    return buf[expected.len] == 0;
}

pub fn main() void {
    kbSetupOrHalt();
    ra8_isr_globals_enable();
    kbPrint(k_msg_boot);
    const frame = UiRect{ .x = k_kb_frame_x, .y = k_kb_frame_y, .w = k_kb_frame_w, .h = k_kb_frame_h };
    if (ra8_kbd_layout_init(&s_kb, &frame) != k_ra8_ok) kbPanicHalt(k_msg_lay);
    var t = KbdText{};
    if (ra8_kbd_text_init(&t) != k_ra8_ok) kbPanicHalt(k_msg_lay);
    var taps: u32 = 0;
    kbTap(&t, kbKeyOfKind(k_ra8_kbd_key_shift), &taps);
    for (k_kb_word) |ch| kbTap(&t, kbKeyOf(ch), &taps);
    kbTap(&t, kbKeyOfKind(k_ra8_kbd_key_space), &taps);
    kbTap(&t, kbKeyOfKind(k_ra8_kbd_key_layer), &taps);
    kbTap(&t, kbKeyOf('9'), &taps);
    kbTap(&t, kbKeyOfKind(k_ra8_kbd_key_enter), &taps);
    if (!kbStreq(&t.buf, k_kb_expected) or !t.committed) kbPanicHalt(k_msg_miss);
    kbPrint(k_msg_pre);
    kbPrint(t.buf[0..t.len]);
    kbPrint(k_msg_mid);
    kbPrintUint(if (t.committed) 1 else 0);
    kbPrint(k_msg_taps);
    kbPrintUint(taps);
    kbPrint(k_msg_ok);
    while (true) {
        asm volatile ("wfi");
    }
}
