//! Native-SDHI block-device + ra8_io VFS demo entry point.

const k_uart_baud: u32 = 115200;
const k_sdhi_instance: u8 = 1;
const k_ra8_ok: u16 = 0;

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
extern fn sdhi_demo_run() callconv(.c) ra8_err_t;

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
