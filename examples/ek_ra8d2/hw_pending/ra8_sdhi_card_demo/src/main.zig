//! Native SDHI raw block round-trip smoke demo.

const k_uart_baud: u32 = 115200;
const k_instance: u8 = 1;
const k_block_bytes: usize = 512;
const k_test_lba: u32 = 64;
const k_block_count: u32 = 1;
const k_prng_seed: u32 = 0xC0FFEE11;
const k_prng_mul: u32 = 1664525;
const k_prng_add: u32 = 1013904223;
const k_prng_byte_shift: u5 = 16;
const k_ra8_ok: u16 = 0;
const k_ra8_err_out_of_range: u16 = 520;
const k_ra8_err_checksum_mismatch: u16 = 1282;
const k_ra8_sdhi_bus_width_4bit: u8 = 4;

const ra8_err_t = u16;
const ra8_board_bringup_cfg_t = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_sdcard_cfg_t = extern struct { instance: u8 = 0, bus_width: u8 = 0 };

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_sdhi_pins_init() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_sdhi_pins_init() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_sdhi_pins_init());
}
extern fn ra8_sdcard_init(cfg: *const ra8_sdcard_cfg_t) callconv(.c) ra8_err_t;
extern fn ra8_sdcard_get_capacity(out_blocks: *u32) callconv(.c) ra8_err_t;
extern fn ra8_sdcard_write_blocks(lba: u32, buf: [*]const u8, count: u32) callconv(.c) ra8_err_t;
extern fn ra8_sdcard_read_blocks(lba: u32, buf: [*]u8, count: u32) callconv(.c) ra8_err_t;
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_log_init() callconv(.c) void;

var s_payload: [k_block_bytes]u8 = @splat(0);
var s_readback: [k_block_bytes]u8 = @splat(0);

fn puts(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn fillPayload() void {
    var state: u32 = k_prng_seed;
    for (&s_payload) |*b| {
        state = state *% k_prng_mul +% k_prng_add;
        b.* = @truncate(state >> k_prng_byte_shift);
    }
}

fn roundtrip() ra8_err_t {
    var blocks: u32 = 0;
    var err = ra8_sdcard_get_capacity(&blocks);
    if (err != k_ra8_ok) return err;
    if (blocks <= k_test_lba) return k_ra8_err_out_of_range;
    err = ra8_sdcard_write_blocks(k_test_lba, &s_payload, k_block_count);
    if (err != k_ra8_ok) return err;
    @memset(&s_readback, 0);
    err = ra8_sdcard_read_blocks(k_test_lba, &s_readback, k_block_count);
    if (err != k_ra8_ok) return err;
    for (s_payload, s_readback) |a, b| {
        if (a != b) return k_ra8_err_checksum_mismatch;
    }
    return k_ra8_ok;
}

pub fn main() void {
    const bcfg = ra8_board_bringup_cfg_t{ .console_baud = k_uart_baud };
    var bout = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) panicHalt();
    if (ra8_board_sdhi_pins_init() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    ra8_log_init();
    puts("ra8_sdhi_card_demo: boot\r\n");
    const cfg = ra8_sdcard_cfg_t{ .instance = k_instance, .bus_width = k_ra8_sdhi_bus_width_4bit };
    if (ra8_sdcard_init(&cfg) != k_ra8_ok) {
        puts("ra8_sdhi_card_demo: FAIL init\r\n");
        panicHalt();
    }
    puts("ra8_sdhi_card_demo: card ready\r\n");
    fillPayload();
    if (roundtrip() != k_ra8_ok) {
        puts("ra8_sdhi_card_demo: FAIL\r\n");
        panicHalt();
    }
    puts("ra8_sdhi_card_demo: native SDHI block round-trip PASS\r\n");
    _ = ra8_board_uart_console_flush();
    panicHalt();
}
