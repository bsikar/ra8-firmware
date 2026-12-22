//! SPI-mode SD card round-trip HIL demo for the EK-RA8D2.

const k_ra8_ok: u32 = 0;
const k_sd_decimal_base: u32 = 10;
const k_sd_prng_byte_shift: u5 = 16;
const k_sd_byte_mask: u32 = 0xFF;
const k_sd_demo_uart_baud: u32 = 115200;
const k_sd_demo_spi_channel: u8 = 0;
const k_sd_demo_payload_bytes: u32 = 4096;
const k_sd_demo_prng_seed: u32 = 0x5EEDC0DE;
const k_sd_demo_prng_mul: u32 = 1664525;
const k_sd_demo_prng_add: u32 = 1013904223;
const k_sd_demo_blocks_per_mib: u32 = 2048;

const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_pmod2: u8 = 0;
const k_ra8_sdmmc_spi_clock_init_hz: u32 = 400000;
const k_ra8_spi_mode_0: u8 = 0;
const k_ra8_fs_mode_read: u8 = 0;

const k_msg_boot = "sd: boot\r\n";
const k_msg_init_ok = "sd: card ready\r\n";
const k_msg_mount_ok = "sd: fs mounted\r\n";
const k_msg_ok = "sd: roundtrip ok\r\n";
const k_msg_card_pre = "sd: card=";
const k_msg_mb_suf = " MB\r\n";
const k_msg_init_fail = "sd: FAIL init\r\n";
const k_msg_mount_fail = "sd: FAIL mount\r\n";
const k_msg_write_fail = "sd: FAIL write\r\n";
const k_msg_read_fail = "sd: FAIL read\r\n";
const k_msg_cmp_pre = "sd: FAIL @ offset ";
const k_msg_eol = "\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
const ClockMod = extern struct {
    kind: u8 = 0,
    index: u8 = 0,
};
const SciSpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclk_hz: u32 = 0,
    mode: u8 = 0,
    lsb_first: bool = false,
};
const Transport = extern struct {
    set_clock: ?*const fn (?*anyopaque, u32) callconv(.c) u32 = null,
    cs: ?*const fn (?*anyopaque, bool) callconv(.c) u32 = null,
    xfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u32) callconv(.c) u32 = null,
    ctx: ?*anyopaque = null,
};
const FsBackend = extern struct {
    read_block: ?*const anyopaque = null,
    write_block: ?*const anyopaque = null,
    get_capacity: ?*const anyopaque = null,
    erase_blocks: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_board_clock() ?*const anyopaque;
inline fn fw_clock_rate_for(clk: ?*const anyopaque, mod: ClockMod, out_hz: *u32) u32 {
    const Abi = struct {
        extern fn fw_clock_rate_for(clk: ?*const anyopaque, mod: ClockMod, out_hz: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_clock_rate_for(clk, mod, out_hz));
}
extern fn ra8_board_pmod2_spi_bus_init() callconv(.c) u32;
extern fn ra8_board_pmod2_spi_cs_set(asserted: bool) callconv(.c) u32;
inline fn ra8_sci_spi_init(channel: u8, cfg: *const SciSpiCfg) u32 {
    const Abi = struct {
        extern fn ra8_sci_spi_init(channel: u8, cfg: *const SciSpiCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_spi_init(channel, cfg));
}
inline fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) u32 {
    const Abi = struct {
        extern fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_spi_set_clock(channel, baud_hz, pclk_hz));
}
inline fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u32 {
    const Abi = struct {
        extern fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_spi_xfer(channel, tx, rx, len));
}
inline fn ra8_sdmmc_spi_init(t: *const Transport) u32 {
    const Abi = struct {
        extern fn ra8_sdmmc_spi_init(t: *const Transport) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdmmc_spi_init(t));
}
inline fn ra8_sdmmc_spi_get_capacity(out_blocks: *u32) u32 {
    const Abi = struct {
        extern fn ra8_sdmmc_spi_get_capacity(out_blocks: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdmmc_spi_get_capacity(out_blocks));
}
inline fn ra8_sdmmc_spi_bind_fs_backend(out_backend: *FsBackend) u32 {
    const Abi = struct {
        extern fn ra8_sdmmc_spi_bind_fs_backend(out_backend: *FsBackend) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdmmc_spi_bind_fs_backend(out_backend));
}
inline fn ra8_fs_mount(backend: *const FsBackend, out_handle: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_fs_mount(backend: *const FsBackend, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_mount(backend, out_handle));
}
inline fn ra8_fs_open(handle: ?*anyopaque, path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_fs_open(handle: ?*anyopaque, path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_open(handle, path, mode, out_file));
}
inline fn ra8_fs_close(file: ?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_fs_close(file: ?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_close(file));
}
inline fn ra8_fs_write_file(handle: ?*anyopaque, path: [*:0]const u8, data: [*]const u8, len: u32) u32 {
    const Abi = struct {
        extern fn ra8_fs_write_file(handle: ?*anyopaque, path: [*:0]const u8, data: [*]const u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_write_file(handle, path, data, len));
}
inline fn ra8_fs_read(file: ?*anyopaque, buf: [*]u8, max_len: u32, got_len: *u32) u32 {
    const Abi = struct {
        extern fn ra8_fs_read(file: ?*anyopaque, buf: [*]u8, max_len: u32, got_len: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_read(file, buf, max_len, got_len));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;

var s_payload: [k_sd_demo_payload_bytes]u8 = undefined;
var s_readback: [k_sd_demo_payload_bytes]u8 = undefined;

fn print(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn printU32(val_in: u32) void {
    var buf: [11]u8 = undefined;
    var pos: usize = buf.len;
    var v = val_in;
    if (v == 0) {
        pos -= 1;
        buf[pos] = '0';
    } else {
        while (v > 0 and pos > 0) {
            pos -= 1;
            buf[pos] = @intCast('0' + (v % k_sd_decimal_base));
            v /= k_sd_decimal_base;
        }
    }
    print(buf[pos..]);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn spiSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) u32 {
    const pclka_ptr: *const u32 = @ptrCast(@alignCast(ctx orelse return 259));
    return ra8_sci_spi_set_clock(k_sd_demo_spi_channel, hz, pclka_ptr.*);
}

fn spiCs(_: ?*anyopaque, asserted: bool) callconv(.c) u32 {
    return ra8_board_pmod2_spi_cs_set(asserted);
}

fn spiXfer(_: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u32 {
    return ra8_sci_spi_xfer(k_sd_demo_spi_channel, tx, rx, len);
}

fn fillPayload(buf: *[k_sd_demo_payload_bytes]u8) void {
    var state: u32 = k_sd_demo_prng_seed;
    for (buf) |*b| {
        state = state *% k_sd_demo_prng_mul +% k_sd_demo_prng_add;
        b.* = @intCast((state >> k_sd_prng_byte_shift) & k_sd_byte_mask);
    }
}

fn writePayload(mount: ?*anyopaque, payload: []const u8) u32 {
    var existing: ?*anyopaque = null;
    if (ra8_fs_open(mount, "TEST.TXT", k_ra8_fs_mode_read, &existing) == k_ra8_ok) {
        return ra8_fs_close(existing);
    }
    return ra8_fs_write_file(mount, "TEST.TXT", payload.ptr, @intCast(payload.len));
}

fn readPayload(mount: ?*anyopaque, buf: []u8, out_len: *u32) u32 {
    var f: ?*anyopaque = null;
    var err = ra8_fs_open(mount, "TEST.TXT", k_ra8_fs_mode_read, &f);
    if (err != k_ra8_ok) return err;
    err = ra8_fs_read(f, buf.ptr, @intCast(buf.len), out_len);
    if (err != k_ra8_ok) {
        _ = ra8_fs_close(f);
        return err;
    }
    return ra8_fs_close(f);
}

pub fn main() void {
    var pclka_hz: u32 = 0;
    const bcfg: BringupCfg = .{ .console_baud = k_sd_demo_uart_baud };
    var bout: BringupOut = .{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) panicHalt();
    const clk_spi: ClockMod = .{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_pmod2,
    };
    if (fw_clock_rate_for(ra8_board_clock(), clk_spi, &pclka_hz) != k_ra8_ok) panicHalt();
    if (ra8_board_pmod2_spi_bus_init() != k_ra8_ok) panicHalt();
    const spi_cfg: SciSpiCfg = .{
        .baud_hz = k_ra8_sdmmc_spi_clock_init_hz,
        .pclk_hz = pclka_hz,
        .mode = k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    if (ra8_sci_spi_init(k_sd_demo_spi_channel, &spi_cfg) != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    print(k_msg_boot);
    const transport: Transport = .{
        .set_clock = spiSetClock,
        .cs = spiCs,
        .xfer = spiXfer,
        .ctx = &pclka_hz,
    };
    if (ra8_sdmmc_spi_init(&transport) != k_ra8_ok) {
        print(k_msg_init_fail);
        panicHalt();
    }
    print(k_msg_init_ok);
    var cap_blocks: u32 = 0;
    _ = ra8_sdmmc_spi_get_capacity(&cap_blocks);
    print(k_msg_card_pre);
    printU32(cap_blocks / k_sd_demo_blocks_per_mib);
    print(k_msg_mb_suf);

    var backend: FsBackend = .{};
    if (ra8_sdmmc_spi_bind_fs_backend(&backend) != k_ra8_ok) {
        print(k_msg_mount_fail);
        panicHalt();
    }
    var mount: ?*anyopaque = null;
    if (ra8_fs_mount(&backend, &mount) != k_ra8_ok) {
        print(k_msg_mount_fail);
        panicHalt();
    }
    print(k_msg_mount_ok);

    fillPayload(&s_payload);
    if (writePayload(mount, &s_payload) != k_ra8_ok) {
        print(k_msg_write_fail);
        panicHalt();
    }
    var got: u32 = 0;
    if (readPayload(mount, &s_readback, &got) != k_ra8_ok) {
        print(k_msg_read_fail);
        panicHalt();
    }
    if (got != k_sd_demo_payload_bytes) {
        print(k_msg_cmp_pre);
        printU32(got);
        print(k_msg_eol);
        panicHalt();
    }
    for (0..k_sd_demo_payload_bytes) |i| {
        if (s_payload[i] != s_readback[i]) {
            print(k_msg_cmp_pre);
            printU32(@intCast(i));
            print(k_msg_eol);
            panicHalt();
        }
    }
    print(k_msg_ok);

    panicHalt();
}
