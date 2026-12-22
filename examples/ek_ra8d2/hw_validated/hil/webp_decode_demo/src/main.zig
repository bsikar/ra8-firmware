//! On-target WebP decode smoke test (fw_webp over vendored libwebp).

const k_baud: u32 = 115200;
const k_dim: u32 = 8;
const k_bpp: u32 = 4;
const k_stride: usize = k_dim * k_bpp;
const k_fb_bytes: usize = k_dim * k_stride;
const k_scratch_bytes: usize = 256 * 1024;
const k_probe_r: u8 = 32;
const k_probe_a: u8 = 255;
const k_ra8_ok: u16 = 0;

const ra8_err_t = u16;
const ra8_board_bringup_cfg_t = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_webp_arena_t = extern struct { base: [*]u8, cap: usize, offset: usize = 0, live: usize = 0, high_water: usize = 0 };

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn fw_webp_decode_rgba(data: [*]const u8, size: usize, arena: *ra8_webp_arena_t, out_rgba: [*]u8, out_stride: usize, out_capacity: usize, out_w: *u32, out_h: *u32) callconv(.c) ra8_err_t;

const k_webp_lossless = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x2C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56,
    0x50, 0x38, 0x4C, 0x1F, 0x00, 0x00, 0x00, 0x2F, 0x07, 0xC0, 0x01, 0x00, 0xCD,
    0x65, 0x44, 0xFF, 0x63, 0x17, 0x85, 0x28, 0x78, 0xFF, 0x03, 0x42, 0x02, 0xC2,
    0x14, 0xFF, 0x77, 0x6A, 0x0E, 0x0C, 0x48, 0xC4, 0x04, 0x80, 0xAD, 0x0D, 0x00,
};

var s_scratch: [k_scratch_bytes]u8 align(16) = @splat(0);
var s_fb: [k_fb_bytes]u8 align(16) = @splat(0);

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn decodeOk() bool {
    var arena = ra8_webp_arena_t{ .base = &s_scratch, .cap = s_scratch.len };
    var w: u32 = 0;
    var h: u32 = 0;
    const e = fw_webp_decode_rgba(&k_webp_lossless, k_webp_lossless.len, &arena, &s_fb, k_stride, s_fb.len, &w, &h);
    if (e != k_ra8_ok or w != k_dim or h != k_dim) return false;
    const off = k_stride + k_bpp;
    return s_fb[off + 0] == k_probe_r and s_fb[off + 1] == k_probe_r and s_fb[off + 2] == k_probe_r and s_fb[off + 3] == k_probe_a;
}

pub fn main() void {
    const cfg = ra8_board_bringup_cfg_t{ .console_baud = k_baud };
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    const banner = if (decodeOk()) "webp: PASS 8x8\r\n" else "webp: FAIL\r\n";
    _ = ra8_board_uart_console_write(banner.ptr, banner.len);
    panicHalt();
}
