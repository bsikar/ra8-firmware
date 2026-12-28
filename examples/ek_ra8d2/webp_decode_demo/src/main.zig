//! On-target WebP decode smoke test (pure-Zig fw_webp).

const board = @import("ra8_board");
const fw_webp = @import("fw_webp");

const baud: u32 = 115200;
const dim: u32 = 8;
const bpp: u32 = 4;
const stride: usize = dim * bpp;
const fb_bytes: usize = dim * stride;
const scratch_bytes: usize = 256 * 1024;
const probe_r: u8 = 32;
const probe_a: u8 = 255;
const k_ra8_ok: u16 = 0;

const Ra8Err = u16;
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) Ra8Err {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}

const webp_lossless = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x2C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56,
    0x50, 0x38, 0x4C, 0x1F, 0x00, 0x00, 0x00, 0x2F, 0x07, 0xC0, 0x01, 0x00, 0xCD,
    0x65, 0x44, 0xFF, 0x63, 0x17, 0x85, 0x28, 0x78, 0xFF, 0x03, 0x42, 0x02, 0xC2,
    0x14, 0xFF, 0x77, 0x6A, 0x0E, 0x0C, 0x48, 0xC4, 0x04, 0x80, 0xAD, 0x0D, 0x00,
};

var scratch: [scratch_bytes]u8 align(16) = @splat(0);
var fb: [fb_bytes]u8 align(16) = @splat(0);

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn decodeOk() bool {
    var arena = fw_webp.Scratch{ .base = &scratch, .cap = scratch.len };
    const dims = fw_webp.decodeRgba(&webp_lossless, &arena, &fb, stride) catch return false;
    if (dims.width != dim or dims.height != dim) return false;
    const off = stride + bpp;
    return fb[off + 0] == probe_r and fb[off + 1] == probe_r and fb[off + 2] == probe_r and fb[off + 3] == probe_a;
}

pub fn main() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    const banner = if (decodeOk()) "webp: PASS 8x8\r\n" else "webp: FAIL\r\n";
    _ = ra8_board_uart_console_write(banner.ptr, banner.len);
    panicHalt();
}
