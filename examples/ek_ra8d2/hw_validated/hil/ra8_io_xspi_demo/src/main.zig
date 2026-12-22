const rt = @import("ra8_io_roundtrip.zig");

const k_ra8_ok: u32 = 0;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_psel_sci_async: u8 = 4;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_console: u8 = 3;
const k_ra8_xspi_lio_1s1s1s: u32 = 0;

const k_demo_uart_chan: u8 = 8;
const k_demo_uart_baud: u32 = 115200;
const k_demo_xspi_inst: u8 = 0;
const k_demo_xspi_base: u32 = 0;
const k_demo_disk_blocks: u32 = 512;
const k_demo_payload: u32 = 256;
const k_demo_txd: u16 = (13 << 8) | 2;
const k_demo_rxd: u16 = (13 << 8) | 3;

const FwClockModule = extern struct { kind: u8, index: u8 };
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8SciCfg = extern struct { baud: u32, data_bits: u8, parity: u8, stop_bits: u8, pclk_hz: u32 };
const Ra8IoBlockdev = extern struct { bytes: [8]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoBlockdevXspiState = extern struct { bytes: [16]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8FsBackend = extern struct { bytes: [20]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoStream = extern struct { bytes: [8]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoStreamUartState = extern struct { bytes: [1]u8 = @splat(0) };

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
inline fn fw_clock_rate_for(clk: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) u32 {
    const Abi = struct {
        extern fn fw_clock_rate_for(clk: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_clock_rate_for(clk, mod, out_hz));
}
inline fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) u32 {
    const Abi = struct {
        extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_pfs_route_peripheral(pin, psel, owner));
}
inline fn ra8_sci_init(chan: u8, cfg: *const Ra8SciCfg) u32 {
    const Abi = struct {
        extern fn ra8_sci_init(chan: u8, cfg: *const Ra8SciCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_init(chan, cfg));
}
inline fn ra8_sci_flush(chan: u8) u32 {
    const Abi = struct {
        extern fn ra8_sci_flush(chan: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_flush(chan));
}
inline fn ra8_io_stream_uart_init(s: *Ra8IoStream, st: *Ra8IoStreamUartState, chan: u8) u32 {
    const Abi = struct {
        extern fn ra8_io_stream_uart_init(s: *Ra8IoStream, st: *Ra8IoStreamUartState, chan: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_stream_uart_init(s, st, chan));
}
inline fn ra8_io_log_attach(s: *Ra8IoStream) u32 {
    const Abi = struct {
        extern fn ra8_io_log_attach(s: *Ra8IoStream) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_log_attach(s));
}
inline fn ra8_io_stream_puts(s: *Ra8IoStream, msg: [*:0]const u8) u32 {
    const Abi = struct {
        extern fn ra8_io_stream_puts(s: *Ra8IoStream, msg: [*:0]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_stream_puts(s, msg));
}
extern fn ra8_board_xspi_pins_init() callconv(.c) u32;
inline fn ra8_xspi_init(inst: u8, mode: u32) u32 {
    const Abi = struct {
        extern fn ra8_xspi_init(inst: u8, mode: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_xspi_init(inst, mode));
}
inline fn ra8_io_blockdev_xspi_init(bd: *Ra8IoBlockdev, state: *Ra8IoBlockdevXspiState, inst: u8, base: u32, blocks: u32, ro: bool) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_xspi_init(bd: *Ra8IoBlockdev, state: *Ra8IoBlockdevXspiState, inst: u8, base: u32, blocks: u32, ro: bool) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_xspi_init(bd, state, inst, base, blocks, ro));
}

const s_tag: [*:0]const u8 = "ra8_io_xspi_demo";
const s_params = rt.RoundtripParams{
    .vfs_prefix = "xs",
    .fat_type = k_ra8_fs_type_fat12,
    .volume_label = "RAIOXS",
    .log_tag = s_tag,
    .root_file = "",
    .root_path = "",
    .root_bytes = 0,
    .subdir_path = "xs:/CFG",
    .subdir_file = "xs:/CFG/SET.BIN",
    .subdir_bytes = k_demo_payload,
};

var s_bd = Ra8IoBlockdev{};
var s_xstate = Ra8IoBlockdevXspiState{};
var s_be = Ra8FsBackend{};
var s_uart = Ra8IoStream{};
var s_ust = Ra8IoStreamUartState{};

fn demoPrint(msg: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, msg);
}

fn setupOrHalt() void {
    var pclka_hz: u32 = 0;
    const bcfg = Ra8BoardBringupCfg{};
    var bout = Ra8BoardBringupOut{};
    const cmod = FwClockModule{ .kind = k_fw_clock_module_uart, .index = k_ra8_board_clock_uart_console };
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok or
        fw_clock_rate_for(ra8_board_clock(), cmod, &pclka_hz) != k_ra8_ok or
        ra8_pfs_route_peripheral(k_demo_txd, k_ra8_psel_sci_async, "demo.txd") != k_ra8_ok or
        ra8_pfs_route_peripheral(k_demo_rxd, k_ra8_psel_sci_async, "demo.rxd") != k_ra8_ok)
    {
        while (true) {}
    }
    const scfg = Ra8SciCfg{
        .baud = k_demo_uart_baud,
        .data_bits = k_ra8_sci_data_8,
        .parity = k_ra8_sci_parity_none,
        .stop_bits = k_ra8_sci_stop_1,
        .pclk_hz = pclka_hz,
    };
    if (ra8_sci_init(k_demo_uart_chan, &scfg) != k_ra8_ok) {
        while (true) {}
    }
}

fn demoRun() u32 {
    var e = rt.check(ra8_board_xspi_pins_init(), s_tag, "xspi pins");
    if (e != k_ra8_ok) return e;
    e = rt.check(ra8_xspi_init(k_demo_xspi_inst, k_ra8_xspi_lio_1s1s1s), s_tag, "xspi init");
    if (e != k_ra8_ok) return e;
    e = rt.check(ra8_io_blockdev_xspi_init(&s_bd, &s_xstate, k_demo_xspi_inst, k_demo_xspi_base, k_demo_disk_blocks, false), s_tag, "blockdev init");
    if (e != k_ra8_ok) return e;
    var mnt: ?*anyopaque = null;
    e = rt.check(rt.roundtripMount(&s_bd, &s_params, &s_be, &mnt), s_tag, "mount");
    if (e != k_ra8_ok) return e;
    return rt.roundtripSubdirFile(&s_params);
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = ra8_io_stream_uart_init(&s_uart, &s_ust, k_demo_uart_chan);
    _ = ra8_io_log_attach(&s_uart);
    demoPrint("ra8_io_xspi_demo: boot\r\n");

    if (demoRun() == k_ra8_ok) {
        demoPrint("ra8_io_xspi_demo: xs:/CFG/SET.BIN 256 bytes PASS\r\n");
    } else {
        demoPrint("ra8_io_xspi_demo: FAIL\r\n");
    }
    _ = ra8_sci_flush(k_demo_uart_chan);
    while (true) {}
}
