const std = @import("std");
const crypto = @import("fw_crypto");
const rot = @import("ra8_rot");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");
const tls = @import("fw_tls");
const psa_kat = @import("example_helpers").psa_kat;

comptime {
    _ = @import("example_helpers").psa_kat;
}

const k_ra8_ok: u32 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_rot_baud: u32 = 115200;
const k_rot_period_ms: u32 = 1000;
const k_rot_heap_bytes: usize = 0x10000;
const k_rot_tamper_bit: u8 = 0x01;
const k_rot_fixture_body_len: u32 = 66;

const k_rot_fixture_image = [182]u8{
    0x52, 0x41, 0x38, 0x44, 0x32, 0x20, 0x72, 0x6F, 0x6F, 0x74, 0x2D, 0x6F, 0x66, 0x2D, 0x74, 0x72,
    0x75, 0x73, 0x74, 0x20, 0x6F, 0x6E, 0x2D, 0x73, 0x69, 0x6C, 0x69, 0x63, 0x6F, 0x6E, 0x20, 0x76,
    0x65, 0x72, 0x69, 0x66, 0x79, 0x20, 0x48, 0x49, 0x4C, 0x20, 0x66, 0x69, 0x78, 0x74, 0x75, 0x72,
    0x65, 0x2E, 0x20, 0x53, 0x69, 0x67, 0x6E, 0x65, 0x64, 0x20, 0x62, 0x6F, 0x64, 0x79, 0x20, 0x76,
    0x31, 0x2E, 0x31, 0x54, 0x4F, 0x52, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x42, 0x00,
    0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0xD3, 0x11, 0x9C, 0xDA, 0x91, 0x16, 0x0B, 0x9F, 0x44, 0x1E,
    0xBE, 0x76, 0x41, 0xF7, 0xCD, 0x17, 0x8E, 0x4E, 0x84, 0xFA, 0x80, 0x51, 0xF6, 0x78, 0x58, 0x28,
    0x08, 0xC3, 0xE0, 0xA9, 0x76, 0x62, 0x66, 0x01, 0x49, 0x50, 0xA0, 0x22, 0x7E, 0xB5, 0x17, 0x7C,
    0xE6, 0x3D, 0x08, 0x7A, 0xEA, 0xAD, 0x65, 0x07, 0xA2, 0xD8, 0xDF, 0xDB, 0x60, 0xB8, 0x0F, 0xE9,
    0x8B, 0xA3, 0x44, 0x98, 0x7A, 0x29, 0xA7, 0xC8, 0xA5, 0xBE, 0xA6, 0x84, 0x42, 0x98, 0x81, 0x87,
    0x96, 0x6B, 0x0E, 0x25, 0xBB, 0xA8, 0xA0, 0xAC, 0xDA, 0x51, 0xBE, 0xE0, 0xB2, 0xCA, 0xF6, 0x32,
    0xB4, 0x7A, 0x72, 0x2B, 0xBB, 0x32,
};

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8RotTrailer = extern struct {
    bytes: [116]u8,
    _align: [0]u32 = .{},
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u32 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32 {
    return board.abi.ra8_board_uart_console_write(data, len);
}
const ra8_board_led_toggle = board.leds.toggle;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;
fn fw_tls_mem_init(buf: [*]u8, len: usize) void {
    tls.crypto_api.setExternalRandom(psa_kat.fw_tls_external_get_random);
    tls.crypto_api.fw_tls_mem_init(buf, len);
}
const fw_crypto_init = crypto.abi.fw_crypto_init;
inline fn ra8_rot_trailer_after(image_base: *const anyopaque, body_len: u32) ?*const Ra8RotTrailer {
    return @ptrCast(@alignCast(rot.abi.ra8_rot_trailer_after(image_base, body_len)));
}
const ra8_rot_verify_image = rot.abi.ra8_rot_verify_image;

const k_rot_msg_pass = "rot verify: PASS\r\n";
const k_rot_msg_fail = "rot verify: FAIL\r\n";
const k_rot_diag_boot = "rot: boot (console up)\r\n";
const k_rot_diag_psa_fail = "rot: psa_init FAIL\r\n";
const k_rot_diag_psa_ok = "rot: psa_init ok\r\n";
const k_rot_diag_genuine = "rot: genuine image ACCEPTED\r\n";
const k_rot_diag_no_gen = "rot: genuine image REJECTED (bug)\r\n";
const k_rot_diag_tamper = "rot: tampered image REJECTED\r\n";
const k_rot_diag_no_tamp = "rot: tampered image ACCEPTED (bug)\r\n";

const k_rot_align_pad: usize = (4 - (k_rot_fixture_body_len % 4)) % 4;

var s_rot_heap: [k_rot_heap_bytes]u8 = @splat(0);
var s_rot_buf: [k_rot_align_pad + k_rot_fixture_image.len]u8 align(4) = @splat(0);

fn rotWrite(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn rotGenuineOk() bool {
    const img = s_rot_buf[k_rot_align_pad..];
    @memcpy(img, &k_rot_fixture_image);
    const trailer = ra8_rot_trailer_after(img.ptr, k_rot_fixture_body_len) orelse return false;
    return ra8_rot_verify_image(img.ptr, k_rot_fixture_body_len, trailer) == k_ra8_ok;
}

fn rotTamperRejected() bool {
    const img = s_rot_buf[k_rot_align_pad..];
    @memcpy(img, &k_rot_fixture_image);
    img[0] ^= k_rot_tamper_bit;
    const trailer = ra8_rot_trailer_after(img.ptr, k_rot_fixture_body_len) orelse return false;
    return ra8_rot_verify_image(img.ptr, k_rot_fixture_body_len, trailer) != k_ra8_ok;
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = k_rot_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    rotWrite(k_rot_diag_boot);
    fw_tls_mem_init(&s_rot_heap, s_rot_heap.len);
    if (fw_crypto_init() != k_ra8_ok) {
        rotWrite(k_rot_diag_psa_fail);
        panicHalt();
    }
    rotWrite(k_rot_diag_psa_ok);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    while (true) {
        var ok = true;
        if (rotGenuineOk()) {
            rotWrite(k_rot_diag_genuine);
        } else {
            rotWrite(k_rot_diag_no_gen);
            ok = false;
        }
        if (rotTamperRejected()) {
            rotWrite(k_rot_diag_tamper);
        } else {
            rotWrite(k_rot_diag_no_tamp);
            ok = false;
        }
        if (ok) {
            rotWrite(k_rot_msg_pass);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            rotWrite(k_rot_msg_fail);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        ra8_delay_ms(k_rot_period_ms);
    }
}
