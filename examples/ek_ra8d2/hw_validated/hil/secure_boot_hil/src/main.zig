//! On-silicon enforcing secure boot: reject tampered image, launch signed one.

const payload = @import("signed_payload.zig");
const psa_kat = @import("psa_kat.zig");

comptime {
    _ = psa_kat;
}

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_fw_clock_module_core: u8 = 1;
const k_ra8_dfu_run_base: u32 = 0x22020000;

const k_sb_baud: u32 = 115200;
const k_sb_heap_bytes: usize = 0x10000;
const k_sb_mrcfreq_mhz: u16 = 250;
const k_sb_mrefreq_mhz: u8 = 125;
const k_sb_tamper_bit: u8 = 0x01;

const FwClockModule = extern struct { kind: u8 = 0, index: u8 = 0 };
const FlashCfg = extern struct {
    mrcfreq_mhz: u16 = 0,
    mrefreq_mhz: u8 = 0,
    prefetch_en: bool = false,
    ecc_encoder_enable: bool = false,
    ecc_decoder_enable: bool = false,
};

comptime {
    if (@sizeOf(FwClockModule) != 2) @compileError("FwClockModule size mismatch");
    if (@sizeOf(FlashCfg) != 6) @compileError("FlashCfg size mismatch");
}

extern fn ra8_cgc_init() callconv(.c) u16;
extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
extern fn fw_clock_rate_for(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) callconv(.c) u16;
extern fn ra8_time_init(cpuclk0_hz: u32) callconv(.c) u16;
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
extern fn ra8_flash_init(cfg: *const FlashCfg) callconv(.c) u16;
extern fn fw_tls_mem_init(buf: [*]u8, len: usize) callconv(.c) void;
extern fn fw_crypto_init() callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_dfu_launch(src: usize, img_len: u32, entry: u32) callconv(.c) void;

const k_msg_start = "secure-boot: start\r\n";
const k_msg_psa_fail = "secure-boot: psa_init FAIL\r\n";
const k_msg_rejected = "secure-boot: tampered REJECTED\r\n";
const k_msg_no_reject = "secure-boot: tampered ACCEPTED (bug!)\r\n";
const k_msg_enforcing = "secure-boot: ENFORCING OK -- launching authentic\r\n";
const k_msg_launchfail = "secure-boot: LAUNCH FAILED (authentic rejected -- bug)\r\n";

var s_sb_heap: [k_sb_heap_bytes]u8 = undefined;
var s_sb_tampered: [payload.g_sb_signed_payload.len]u8 align(4) = undefined;

fn writeMsg(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    var cpuclk0_hz: u32 = 0;
    if (ra8_cgc_init() != k_ra8_ok) panicHalt();
    const clk_core = FwClockModule{ .kind = k_fw_clock_module_core, .index = 0 };
    if (fw_clock_rate_for(ra8_board_clock(), clk_core, &cpuclk0_hz) != k_ra8_ok) panicHalt();
    if (ra8_time_init(cpuclk0_hz) != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_sb_baud) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
    const flash_cfg = FlashCfg{
        .mrcfreq_mhz = k_sb_mrcfreq_mhz,
        .mrefreq_mhz = k_sb_mrefreq_mhz,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
    if (ra8_flash_init(&flash_cfg) != k_ra8_ok) panicHalt();
    writeMsg(k_msg_start);
    fw_tls_mem_init(&s_sb_heap, s_sb_heap.len);
    if (fw_crypto_init() != k_ra8_ok) {
        writeMsg(k_msg_psa_fail);
        panicHalt();
    }
}

fn tamperedRejected() bool {
    @memcpy(&s_sb_tampered, &payload.g_sb_signed_payload);
    s_sb_tampered[0] ^= k_sb_tamper_bit;
    ra8_dfu_launch(@intFromPtr(&s_sb_tampered), payload.k_sb_payload_body_len, k_ra8_dfu_run_base);
    return true;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    if (tamperedRejected()) {
        writeMsg(k_msg_rejected);
        _ = ra8_board_led_toggle(k_ra8_board_led1);
    } else {
        writeMsg(k_msg_no_reject);
        _ = ra8_board_led_toggle(k_ra8_board_led2);
        panicHalt();
    }

    writeMsg(k_msg_enforcing);
    ra8_dfu_launch(@intFromPtr(&payload.g_sb_signed_payload), payload.k_sb_payload_body_len, k_ra8_dfu_run_base);

    writeMsg(k_msg_launchfail);
    _ = ra8_board_led_toggle(k_ra8_board_led2);
    panicHalt();
}
