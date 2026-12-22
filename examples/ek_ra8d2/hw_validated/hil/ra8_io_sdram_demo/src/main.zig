const rt = @import("ra8_io_roundtrip.zig");

const k_ra8_ok: u32 = 0;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_psel_sci_async: u8 = 4;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_console: u8 = 3;

const k_demo_uart_chan: u8 = 8;
const k_demo_uart_baud: u32 = 115200;
const k_demo_disk_blocks: u32 = 512;
const k_demo_payload: u32 = 128;
const k_demo_note_len: u32 = 64;
const k_demo_txd: u16 = (13 << 8) | 2;
const k_demo_rxd: u16 = (13 << 8) | 3;

const FwClockModule = extern struct { kind: u8, index: u8 };
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8SciCfg = extern struct { baud: u32, data_bits: u8, parity: u8, stop_bits: u8, pclk_hz: u32 };
const Ra8IoBlockdev = extern struct { bytes: [8]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoBlockdevRamState = extern struct { bytes: [12]u8 = @splat(0), _align: [0]u32 = .{} };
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
inline fn ra8_io_blockdev_sdram_init(bd: *Ra8IoBlockdev, state: *Ra8IoBlockdevRamState, blocks: u32) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_sdram_init(bd: *Ra8IoBlockdev, state: *Ra8IoBlockdevRamState, blocks: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_sdram_init(bd, state, blocks));
}

const s_tag: [*:0]const u8 = "ra8_io_sdram_demo";
const s_params = rt.RoundtripParams{
    .vfs_prefix = "dr",
    .fat_type = k_ra8_fs_type_fat12,
    .volume_label = "RAIOSDRAM",
    .log_tag = s_tag,
    .root_file = "HELLO.TXT",
    .root_path = "dr:/HELLO.TXT",
    .root_bytes = k_demo_payload,
    .subdir_path = "dr:/SUB",
    .subdir_file = "dr:/SUB/NOTE.TXT",
    .subdir_bytes = k_demo_note_len,
};

var s_bd = Ra8IoBlockdev{};
var s_bstate = Ra8IoBlockdevRamState{};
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

fn demoRun(out_mount: *?*anyopaque) u32 {
    var e = rt.check(ra8_io_blockdev_sdram_init(&s_bd, &s_bstate, k_demo_disk_blocks), s_tag, "sdram blockdev init");
    if (e != k_ra8_ok) return e;
    e = rt.check(rt.roundtripMount(&s_bd, &s_params, &s_be, out_mount), s_tag, "mount");
    if (e != k_ra8_ok) return e;
    return rt.roundtripRootFile(out_mount.*, &s_params);
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = ra8_io_stream_uart_init(&s_uart, &s_ust, k_demo_uart_chan);
    _ = ra8_io_log_attach(&s_uart);
    demoPrint("ra8_io_sdram_demo: boot\r\n");

    var mnt: ?*anyopaque = null;
    if (demoRun(&mnt) == k_ra8_ok) {
        demoPrint("ra8_io_sdram_demo: wrote/read 128 bytes dr:/HELLO.TXT PASS\r\n");
        if (rt.roundtripSubdirFile(&s_params) == k_ra8_ok) {
            demoPrint("ra8_io_sdram_demo: mkdir+nested dr:/SUB/NOTE.TXT PASS\r\n");
        } else {
            demoPrint("ra8_io_sdram_demo: mkdir FAIL\r\n");
        }
    } else {
        demoPrint("ra8_io_sdram_demo: FAIL\r\n");
    }
    _ = ra8_sci_flush(k_demo_uart_chan);
    while (true) {}
}
