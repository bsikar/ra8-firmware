//! Native-SDHI block-device + ra8_io VFS demo entry point.

const k_uart_baud: u32 = 115200;
const k_sdhi_instance: u8 = 1;
const k_ra8_ok: u16 = 0;

const ra8_err_t = u16;
const ra8_board_bringup_cfg_t = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_sdcard_cfg_t = extern struct { instance: u8 = 0, bus_width: u8 = 0 };

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
inline fn ra8_board_sdhi_pins_init() ra8_err_t {
    return board.pins.sdhiInit();
}
const ra8_sdcard_init = hal.abi.ra8_sdcard_init;
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) ra8_err_t {
    return board.console.write(data[0..len]);
}
inline fn ra8_board_uart_console_flush() ra8_err_t {
    return board.console.flush();
}
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_log_init = core.log.init;
extern fn sdhi_demo_run() callconv(.c) ra8_err_t;
extern fn ra8_sdhi_get_status(instance: u8, out_mask: ?*u32) callconv(.c) ra8_err_t;

pub export var g_sdhi_status: u32 = 0;

fn puts(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const cfg = ra8_board_bringup_cfg_t{ .console_baud = k_uart_baud };
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_board_sdhi_pins_init() != k_ra8_ok) panicHalt();
}

fn initCardOrHalt() void {
    const cfg = ra8_sdcard_cfg_t{ .instance = k_sdhi_instance };
    if (ra8_sdcard_init(&cfg) != k_ra8_ok) {
        puts("ra8_io_sdhi_demo: FAIL init\r\n");
        panicHalt();
    }
    var sdhi_mask: u32 = 0;
    if (ra8_sdhi_get_status(k_sdhi_instance, &sdhi_mask) == k_ra8_ok) {
        @as(*volatile u32, &g_sdhi_status).* = sdhi_mask;
    }
    puts("ra8_io_sdhi_demo: card ready\r\n");
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    ra8_log_init();
    puts("ra8_io_sdhi_demo: boot\r\n");
    initCardOrHalt();
    if (sdhi_demo_run() != k_ra8_ok) {
        puts("ra8_io_sdhi_demo: FAIL\r\n");
        panicHalt();
    }
    puts("ra8_io_sdhi_demo: sd:/LOGS/A.TXT 512 bytes PASS\r\n");
    _ = ra8_board_uart_console_flush();
    panicHalt();
}
