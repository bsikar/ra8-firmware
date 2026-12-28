//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Format + mount + file-ops HIL demo across FAT12/16/32 and exFAT.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const fs = @import("fw_fs");
const sdmmc_spi = @import("ra8_sdmmc_spi");

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 260;
const k_ra8_err_invalid_size: u16 = 261;
const k_ra8_err_hw_error: u16 = 516;
const k_ra8_err_validation_failed: u16 = 1281;

const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_pmod2: u8 = 0;
const k_ra8_sdmmc_spi_clock_init_hz: u32 = 400_000;
const k_ra8_spi_mode_0: u8 = 0;

const k_ra8_fs_mode_read: u8 = 0;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_fs_type_fat16: u8 = 16;
const k_ra8_fs_type_fat32: u8 = 32;
const k_ra8_fs_type_exfat: u8 = 64;

const k_fs_fmt_uart_baud: u32 = 115_200;
const k_fs_fmt_spi_channel: u8 = 0;
const k_fs_fmt_payload_bytes: usize = 1300;
const k_fs_fmt_prng_seed: u32 = 0xA5F0_0DAD;
const k_fs_fmt_prng_mul: u32 = 1664525;
const k_fs_fmt_prng_add: u32 = 1013904223;

const msg_boot = "fsfmt: boot\r\n";
const msg_card_ok = "fsfmt: card ready\r\n";
const msg_init_fail = "fsfmt: FAIL init\r\n";
const msg_eol = "\r\n";
const msg_fat12 = "FAT12";
const msg_fat16 = "FAT16";
const msg_fat32 = "FAT32";
const msg_exfat = "EXFAT";
const msg_pass_pre = "fsfmt: FS ";
const msg_pass_suf = " FORMAT+MOUNT PASS\r\n";
const msg_all_pass = "fsfmt: FS FORMAT+MOUNT ALL PASS\r\n";
const msg_fail_fmt = " FAIL format\r\n";
const msg_fail_mount = " FAIL mount\r\n";
const msg_fail_type = " FAIL type-mismatch\r\n";
const msg_fail_write = " FAIL write\r\n";
const msg_fail_rename = " FAIL rename\r\n";
const msg_fail_unlink = " FAIL unlink\r\n";
const msg_skip_size = " SKIP: capacity out of range for this type\r\n";

const k_name_a = "FMTTEST.BIN";
const k_name_b = "FMTDONE.BIN";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const ClockModule = extern struct {
    kind: u8 = 0,
    index: u8 = 0,
};

const FwClock = board.clock.FwClock;

const SciSpiCfg = hal.sci_spi.Cfg;

const SdmmcTransport = extern struct {
    set_clock: ?*const fn (?*anyopaque, u32) callconv(.c) u16 = null,
    cs: ?*const fn (?*anyopaque, bool) callconv(.c) u16 = null,
    xfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u32) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

const FsBackend = fs.Backend;

const FsFormatOpts = fs.FormatOpts;

const FsMount = fs.Mount;

const FsFile = fs.File;
const ListdirCb = ?*const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void;

extern fn fw_clock_rate_for(clk: ?*const FwClock, module: ClockModule, out_hz: *u32) u16;

var s_payload: [k_fs_fmt_payload_bytes]u8 = undefined;
var s_readback: [k_fs_fmt_payload_bytes]u8 = undefined;
var s_exfat_listed: u32 = 0;

fn printStr(s: []const u8) void {
    _ = board.console.write(s);
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn typeLabel(fs_type: u8) []const u8 {
    return switch (fs_type) {
        k_ra8_fs_type_fat12 => msg_fat12,
        k_ra8_fs_type_fat16 => msg_fat16,
        k_ra8_fs_type_exfat => msg_exfat,
        else => msg_fat32,
    };
}

fn printLine(fs_type: u8, suffix: []const u8) void {
    printStr(msg_pass_pre);
    printStr(typeLabel(fs_type));
    printStr(suffix);
}

fn spiSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) u16 {
    const raw = ctx orelse return k_ra8_err_invalid_state;
    const pclka_ptr: *const u32 = @ptrCast(@alignCast(raw));
    return hal.abi.ra8_sci_spi_set_clock(k_fs_fmt_spi_channel, hz, pclka_ptr.*);
}

fn spiCs(ctx: ?*anyopaque, asserted: bool) callconv(.c) u16 {
    _ = ctx;
    return board.pins.pmod2SpiCsSet(asserted);
}

fn spiXfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16 {
    _ = ctx;
    return hal.abi.ra8_sci_spi_xfer(k_fs_fmt_spi_channel, tx, rx, len);
}

fn setupOrHalt(out_pclka_hz: *u32) void {
    var pclka_hz: u32 = 0;
    const bringup_cfg = BringupCfg{ .console_baud = k_fs_fmt_uart_baud };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();

    const clk_spi = ClockModule{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_pmod2,
    };
    if (fw_clock_rate_for(board.clock.handle(), clk_spi, &pclka_hz) != k_ra8_ok) panicHalt();
    if (board.pins.pmod2SpiInit() != k_ra8_ok) panicHalt();

    const spi_cfg = SciSpiCfg{
        .baud_hz = k_ra8_sdmmc_spi_clock_init_hz,
        .pclk_hz = pclka_hz,
        .mode = .cpol0_cpha0,
        .lsb_first = false,
    };
    if (hal.abi.ra8_sci_spi_init(k_fs_fmt_spi_channel, &spi_cfg) != k_ra8_ok) panicHalt();
    out_pclka_hz.* = pclka_hz;
}

fn initCardOrHalt(pclka_hz: *u32) void {
    const transport = SdmmcTransport{
        .set_clock = spiSetClock,
        .cs = spiCs,
        .xfer = spiXfer,
        .ctx = @ptrCast(pclka_hz),
    };
    if (sdmmc_spi.abi.ra8_sdmmc_spi_init(&transport) != k_ra8_ok) {
        printStr(msg_init_fail);
        panicHalt();
    }
    printStr(msg_card_ok);
}

fn fillPayload() void {
    var state: u32 = k_fs_fmt_prng_seed;
    for (&s_payload) |*b| {
        state = state *% k_fs_fmt_prng_mul +% k_fs_fmt_prng_add;
        b.* = @truncate(state >> 16);
    }
}

fn payloadsMatch() bool {
    for (s_payload, s_readback) |a, b| {
        if (a != b) return false;
    }
    return true;
}

fn createAndVerify(mount: *FsMount, path: [:0]const u8) u16 {
    var err = fs.abi.ra8_fs_write_file(mount, path, &s_payload, k_fs_fmt_payload_bytes);
    if (err != k_ra8_ok) return err;

    var f: ?*FsFile = null;
    err = fs.abi.ra8_fs_open(mount, path.ptr, k_ra8_fs_mode_read, &f);
    if (err != k_ra8_ok) return err;
    const fh = f orelse return k_ra8_err_invalid_state;

    @memset(&s_readback, 0);
    var got: u32 = 0;
    err = fs.abi.ra8_fs_read(fh, &s_readback, k_fs_fmt_payload_bytes, &got);
    _ = fs.abi.ra8_fs_close(fh);
    if (err != k_ra8_ok) return err;
    if (got != k_fs_fmt_payload_bytes) return k_ra8_err_validation_failed;
    if (!payloadsMatch()) return k_ra8_err_validation_failed;
    return k_ra8_ok;
}

fn renameAndVerify(mount: *FsMount, from: [:0]const u8, to: [:0]const u8) u16 {
    var err = fs.abi.ra8_fs_rename(mount, from.ptr, to.ptr);
    if (err != k_ra8_ok) return err;

    var gone: ?*FsFile = null;
    if (fs.abi.ra8_fs_open(mount, from, k_ra8_fs_mode_read, &gone) == k_ra8_ok) {
        if (gone) |gh| _ = fs.abi.ra8_fs_close(gh);
        return k_ra8_err_invalid_state;
    }

    var f: ?*FsFile = null;
    err = fs.abi.ra8_fs_open(mount, to, k_ra8_fs_mode_read, &f);
    if (err != k_ra8_ok) return err;
    const fh = f orelse return k_ra8_err_invalid_state;

    @memset(&s_readback, 0);
    var got: u32 = 0;
    err = fs.abi.ra8_fs_read(fh, &s_readback, k_fs_fmt_payload_bytes, &got);
    _ = fs.abi.ra8_fs_close(fh);
    if (err != k_ra8_ok) return err;
    if (got != k_fs_fmt_payload_bytes or !payloadsMatch()) return k_ra8_err_validation_failed;
    return k_ra8_ok;
}

fn writeCycle(mount: *FsMount, fs_type: u8) u16 {
    var err = createAndVerify(mount, k_name_a);
    if (err != k_ra8_ok) {
        printLine(fs_type, msg_fail_write);
        return err;
    }
    err = renameAndVerify(mount, k_name_a, k_name_b);
    if (err != k_ra8_ok) {
        printLine(fs_type, msg_fail_rename);
        return err;
    }
    err = fs.abi.ra8_fs_unlink(mount, k_name_b);
    if (err != k_ra8_ok) {
        printLine(fs_type, msg_fail_unlink);
        return err;
    }
    return k_ra8_ok;
}

fn runOneType(fs_type: u8) u16 {
    var backend = FsBackend{};
    if (sdmmc_spi.abi.ra8_sdmmc_spi_bind_fs_backend(&backend) != k_ra8_ok) {
        printLine(fs_type, msg_fail_fmt);
        return k_ra8_err_hw_error;
    }
    const opts = FsFormatOpts{
        .type = fs_type,
        .label = "RAFSFMT",
        .sectors_per_cluster = 0,
    };
    var err = fs.abi.ra8_fs_format(&backend, &opts);
    if (err != k_ra8_ok) {
        if (err != k_ra8_err_invalid_size) printLine(fs_type, msg_fail_fmt);
        return err;
    }
    var mount: ?*FsMount = null;
    err = fs.abi.ra8_fs_mount(&backend, &mount);
    if (err != k_ra8_ok) {
        printLine(fs_type, msg_fail_mount);
        return err;
    }
    const m = mount orelse {
        printLine(fs_type, msg_fail_mount);
        return k_ra8_err_invalid_state;
    };
    if (m.fs_type != fs_type) {
        printLine(fs_type, msg_fail_type);
        _ = fs.abi.ra8_fs_unmount(m);
        return k_ra8_err_validation_failed;
    }
    err = writeCycle(m, fs_type);
    _ = fs.abi.ra8_fs_unmount(m);
    if (err != k_ra8_ok) return err;
    printLine(fs_type, msg_pass_suf);
    return k_ra8_ok;
}

fn countCb(name: [*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    _ = ctx;
    s_exfat_listed += 1;
}

fn assertEmptyRoot(mount: *const FsMount, fs_type: u8) u16 {
    s_exfat_listed = 0;
    const err = fs.abi.ra8_fs_listdir(@constCast(mount), "/", countCb, null);
    if (err != k_ra8_ok or s_exfat_listed != 0) {
        printLine(fs_type, msg_fail_mount);
        return if (err != k_ra8_ok) err else k_ra8_err_validation_failed;
    }
    return k_ra8_ok;
}

fn runExfat() u16 {
    var backend = FsBackend{};
    if (sdmmc_spi.abi.ra8_sdmmc_spi_bind_fs_backend(&backend) != k_ra8_ok) {
        printLine(k_ra8_fs_type_exfat, msg_fail_fmt);
        return k_ra8_err_hw_error;
    }
    const opts = FsFormatOpts{
        .type = k_ra8_fs_type_exfat,
        .label = "RAFSFMT",
        .sectors_per_cluster = 0,
    };
    var err = fs.abi.ra8_fs_format(&backend, &opts);
    if (err != k_ra8_ok) {
        if (err != k_ra8_err_invalid_size) printLine(k_ra8_fs_type_exfat, msg_fail_fmt);
        return err;
    }
    var mount: ?*FsMount = null;
    err = fs.abi.ra8_fs_mount(&backend, &mount);
    if (err != k_ra8_ok) {
        printLine(k_ra8_fs_type_exfat, msg_fail_mount);
        return err;
    }
    const m = mount orelse {
        printLine(k_ra8_fs_type_exfat, msg_fail_mount);
        return k_ra8_err_invalid_state;
    };
    if (m.fs_type != k_ra8_fs_type_exfat) {
        printLine(k_ra8_fs_type_exfat, msg_fail_type);
        _ = fs.abi.ra8_fs_unmount(m);
        return k_ra8_err_validation_failed;
    }
    err = assertEmptyRoot(m, k_ra8_fs_type_exfat);
    if (err == k_ra8_ok) err = writeCycle(m, k_ra8_fs_type_exfat);
    if (err == k_ra8_ok) err = assertEmptyRoot(m, k_ra8_fs_type_exfat);
    _ = fs.abi.ra8_fs_unmount(m);
    if (err != k_ra8_ok) return err;
    printLine(k_ra8_fs_type_exfat, msg_pass_suf);
    return k_ra8_ok;
}

pub fn main() void {
    var pclka_hz: u32 = 0;
    setupOrHalt(&pclka_hz);
    hal.isr.enableGlobals();
    core.log.init();
    printStr(msg_boot);

    initCardOrHalt(&pclka_hz);
    fillPayload();

    const types = [_]u8{ k_ra8_fs_type_fat12, k_ra8_fs_type_fat16, k_ra8_fs_type_fat32 };
    var passed: u32 = 0;
    for (types) |t| {
        const r = runOneType(t);
        if (r == k_ra8_ok) {
            passed += 1;
        } else if (r == k_ra8_err_invalid_size) {
            printLine(t, msg_skip_size);
        } else {
            panicHalt();
        }
    }
    const ex = runExfat();
    if (ex == k_ra8_ok) {
        passed += 1;
    } else if (ex == k_ra8_err_invalid_size) {
        printLine(k_ra8_fs_type_exfat, msg_skip_size);
    } else {
        panicHalt();
    }
    if (passed == 0) panicHalt();
    printStr(msg_all_pass);
    printStr(msg_eol);

    while (true) asm volatile ("wfi");
}
