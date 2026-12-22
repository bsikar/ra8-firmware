const rt = @import("ra8_io_roundtrip.zig");

const k_ra8_ok: u32 = 0;
const k_ra8_fs_type_fat32: u8 = 32;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_pmod2: u8 = 0;

const k_sd_demo_uart_baud: u32 = 115200;
const k_sd_demo_spi_channel: u8 = 0;
const k_sd_demo_payload_bytes: u32 = 512;

const k_ra8_board_pmod2_spi_sck: u16 = (6 << 8) | 1;
const k_ra8_board_pmod2_spi_cipo: u16 = (6 << 8) | 2;
const k_ra8_board_pmod2_spi_copi: u16 = (6 << 8) | 3;
const k_ra8_board_pmod2_spi_cs: u16 = (6 << 8) | 4;

const FwClockModule = extern struct { kind: u8, index: u8 };
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8IoBlockdev = extern struct { bytes: [8]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8FsBackend = extern struct { bytes: [20]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8SdmmcSpiSciPins = extern struct { sck: u16, cipo: u16, copi: u16, cs: u16 };
const Ra8SdmmcSpiTransport = extern struct { bytes: [16]u8 = @splat(0), _align: [0]u32 = .{} };

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
inline fn fw_clock_rate_for(clk: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) u32 {
    const Abi = struct {
        extern fn fw_clock_rate_for(clk: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_clock_rate_for(clk, mod, out_hz));
}
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_board_uart_console_flush() callconv(.c) u32;
inline fn ra8_sdmmc_spi_transport_sci(chan: u8, pclka_hz: u32, pins: *const Ra8SdmmcSpiSciPins, tr: *Ra8SdmmcSpiTransport) u32 {
    const Abi = struct {
        extern fn ra8_sdmmc_spi_transport_sci(chan: u8, pclka_hz: u32, pins: *const Ra8SdmmcSpiSciPins, tr: *Ra8SdmmcSpiTransport) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdmmc_spi_transport_sci(chan, pclka_hz, pins, tr));
}
inline fn ra8_sdmmc_spi_init(tr: *const Ra8SdmmcSpiTransport) u32 {
    const Abi = struct {
        extern fn ra8_sdmmc_spi_init(tr: *const Ra8SdmmcSpiTransport) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdmmc_spi_init(tr));
}
inline fn ra8_io_vfs_init() u32 {
    const Abi = struct {
        extern fn ra8_io_vfs_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_vfs_init());
}
inline fn ra8_io_blockdev_sdspi_init(bd: *Ra8IoBlockdev) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_sdspi_init(bd: *Ra8IoBlockdev) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_sdspi_init(bd));
}

const s_tag: [*:0]const u8 = "ra8_io_sd_demo";
const s_params = rt.RoundtripParams{
    .vfs_prefix = "sd",
    .fat_type = k_ra8_fs_type_fat32,
    .volume_label = "RAIOSD",
    .log_tag = s_tag,
    .root_file = "",
    .root_path = "",
    .root_bytes = 0,
    .subdir_path = "sd:/LOGS",
    .subdir_file = "sd:/LOGS/A.TXT",
    .subdir_bytes = k_sd_demo_payload_bytes,
};

var s_bd = Ra8IoBlockdev{};
var s_be = Ra8FsBackend{};

fn sdPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() u32 {
    var pclka_hz: u32 = 0;
    const bcfg = Ra8BoardBringupCfg{ .console_baud = k_sd_demo_uart_baud };
    var bout = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) panicHalt();
    const mod = FwClockModule{ .kind = k_fw_clock_module_uart, .index = k_ra8_board_clock_uart_pmod2 };
    if (fw_clock_rate_for(ra8_board_clock(), mod, &pclka_hz) != k_ra8_ok) panicHalt();
    return pclka_hz;
}

fn initCardOrHalt(pclka_hz: u32) void {
    const pins = Ra8SdmmcSpiSciPins{
        .sck = k_ra8_board_pmod2_spi_sck,
        .cipo = k_ra8_board_pmod2_spi_cipo,
        .copi = k_ra8_board_pmod2_spi_copi,
        .cs = k_ra8_board_pmod2_spi_cs,
    };
    var tr = Ra8SdmmcSpiTransport{};
    if (ra8_sdmmc_spi_transport_sci(k_sd_demo_spi_channel, pclka_hz, &pins, &tr) != k_ra8_ok or
        ra8_sdmmc_spi_init(&tr) != k_ra8_ok)
    {
        sdPrint("ra8_io_sd_demo: FAIL init\r\n");
        panicHalt();
    }
    sdPrint("ra8_io_sd_demo: card ready\r\n");
}

fn roundtrip() u32 {
    var e = rt.check(ra8_io_vfs_init(), s_tag, "vfs init");
    if (e != k_ra8_ok) return e;
    e = rt.check(ra8_io_blockdev_sdspi_init(&s_bd), s_tag, "sdspi bind");
    if (e != k_ra8_ok) return e;
    var mnt: ?*anyopaque = null;
    e = rt.check(rt.roundtripMount(&s_bd, &s_params, &s_be, &mnt), s_tag, "mount");
    if (e != k_ra8_ok) return e;
    return rt.roundtripSubdirFile(&s_params);
}

pub fn main() void {
    const pclka_hz = setupOrHalt();
    ra8_isr_globals_enable();
    ra8_log_init();
    sdPrint("ra8_io_sd_demo: boot\r\n");

    initCardOrHalt(pclka_hz);

    if (roundtrip() != k_ra8_ok) {
        sdPrint("ra8_io_sd_demo: FAIL\r\n");
        panicHalt();
    }
    sdPrint("ra8_io_sd_demo: sd:/LOGS/A.TXT 512 bytes PASS\r\n");
    _ = ra8_board_uart_console_flush();
    while (true) {
        asm volatile ("wfi");
    }
}
