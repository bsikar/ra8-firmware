//! Native SDHI raw block round-trip smoke demo.

const uart_baud: u32 = 115200;
const instance_val: u8 = 1;
const block_bytes: usize = 512;
const test_lba: u32 = 64;
const block_count: u32 = 1;
const prng_seed: u32 = 0xC0FFEE11;
const prng_mul: u32 = 1664525;
const prng_add: u32 = 1013904223;
const prng_byte_shift: u5 = 16;
const k_ra8_ok: u16 = 0;
const k_ra8_err_out_of_range: u16 = 520;
const k_ra8_err_checksum_mismatch: u16 = 1282;
const k_ra8_sdhi_bus_width_4bit: u8 = 4;

const Ra8Err = u16;
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8SdcardCfg = extern struct { instance: u8 = 0, bus_width: u8 = 0 };

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
inline fn ra8_board_sdhi_pins_init() Ra8Err {
    return board.pins.sdhiInit();
}
const ra8_sdcard_init = hal.abi.ra8_sdcard_init;
const ra8_sdcard_get_capacity = hal.abi.ra8_sdcard_get_capacity;
const ra8_sdcard_write_blocks = hal.abi.ra8_sdcard_write_blocks;
const ra8_sdcard_read_blocks = hal.abi.ra8_sdcard_read_blocks;
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) Ra8Err {
    return board.console.write(data[0..len]);
}
inline fn ra8_board_uart_console_flush() Ra8Err {
    return board.console.flush();
}
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_log_init = core.log.init;

var payload: [block_bytes]u8 = @splat(0);
var readback: [block_bytes]u8 = @splat(0);

fn puts(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn fillPayload() void {
    var state: u32 = prng_seed;
    for (&payload) |*b| {
        state = state *% prng_mul +% prng_add;
        b.* = @truncate(state >> prng_byte_shift);
    }
}

fn roundtrip() Ra8Err {
    var blocks: u32 = 0;
    var err = ra8_sdcard_get_capacity(&blocks);
    if (err != k_ra8_ok) return err;
    if (blocks <= test_lba) return k_ra8_err_out_of_range;
    err = ra8_sdcard_write_blocks(test_lba, &payload, block_count);
    if (err != k_ra8_ok) return err;
    @memset(&readback, 0);
    err = ra8_sdcard_read_blocks(test_lba, &readback, block_count);
    if (err != k_ra8_ok) return err;
    for (payload, readback) |a, b| {
        if (a != b) return k_ra8_err_checksum_mismatch;
    }
    return k_ra8_ok;
}

pub fn main() void {
    const bcfg = Ra8BoardBringupCfg{ .console_baud = uart_baud };
    var bout = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) panicHalt();
    if (ra8_board_sdhi_pins_init() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    ra8_log_init();
    puts("ra8_sdhi_card_demo: boot\r\n");
    const cfg = Ra8SdcardCfg{ .instance = instance_val, .bus_width = k_ra8_sdhi_bus_width_4bit };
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
