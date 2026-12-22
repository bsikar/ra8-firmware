//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Optional SD-card book source for ereader_shelf.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");

const k_sd_spi_chan: u8 = sh.k_ra8_board_pmod2_sci_channel;
const k_sd_spi_module_index: u8 = 0;

var s_pclka_hz: u32 = 0;
var s_backend: sh.Ra8FsBackend = .{};
var s_mount: ?*anyopaque = null;
var s_book: ?*anyopaque = null;
var s_epub_io: sh.EpubStreamFsCtx = .{};

extern fn ra8_board_clock() callconv(.c) *const anyopaque;
inline fn fw_clock_rate_for(clk: *const anyopaque, module: sh.FwClockModule, out_hz: *u32) u32 {
    const Abi = struct {
        extern fn fw_clock_rate_for(clk: *const anyopaque, module: sh.FwClockModule, out_hz: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_clock_rate_for(clk, module, out_hz));
}
extern fn ra8_board_pmod2_spi_bus_init() callconv(.c) u32;
extern fn ra8_board_pmod2_spi_cs_set(asserted: bool) callconv(.c) u32;
inline fn ra8_sci_spi_init(chan: u8, cfg: *const sh.Ra8SciSpiCfg) u32 {
    const Abi = struct {
        extern fn ra8_sci_spi_init(chan: u8, cfg: *const sh.Ra8SciSpiCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_spi_init(chan, cfg));
}
inline fn ra8_sci_spi_set_clock(chan: u8, baud_hz: u32, pclk_hz: u32) u32 {
    const Abi = struct {
        extern fn ra8_sci_spi_set_clock(chan: u8, baud_hz: u32, pclk_hz: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_spi_set_clock(chan, baud_hz, pclk_hz));
}
inline fn ra8_sci_spi_xfer(chan: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u32 {
    const Abi = struct {
        extern fn ra8_sci_spi_xfer(chan: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_spi_xfer(chan, tx, rx, len));
}
inline fn ra8_sdmmc_spi_init(transport: *const sh.Ra8SdmmcSpiTransport) u32 {
    const Abi = struct {
        extern fn ra8_sdmmc_spi_init(transport: *const sh.Ra8SdmmcSpiTransport) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdmmc_spi_init(transport));
}
inline fn ra8_sdmmc_spi_bind_fs_backend(out: *sh.Ra8FsBackend) u32 {
    const Abi = struct {
        extern fn ra8_sdmmc_spi_bind_fs_backend(out: *sh.Ra8FsBackend) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdmmc_spi_bind_fs_backend(out));
}
inline fn ra8_fs_mount(backend: *const sh.Ra8FsBackend, out_handle: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_fs_mount(backend: *const sh.Ra8FsBackend, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_mount(backend, out_handle));
}
extern fn ra8_fs_listdir(mount: *anyopaque, path: [*:0]const u8, cb: *const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void, ctx: ?*anyopaque) callconv(.c) u32;
inline fn ra8_fs_open(mount: *anyopaque, path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_fs_open(mount: *anyopaque, path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_open(mount, path, mode, out_file));
}
inline fn ra8_fs_size(file: *anyopaque, out_size: *u64) u32 {
    const Abi = struct {
        extern fn ra8_fs_size(file: *anyopaque, out_size: *u64) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_size(file, out_size));
}
inline fn ra8_fs_seek(file: *anyopaque, offset: u32) u32 {
    const Abi = struct {
        extern fn ra8_fs_seek(file: *anyopaque, offset: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_seek(file, offset));
}
inline fn ra8_fs_read(file: *anyopaque, buf: [*]u8, len: u32, out_got: *u32) u32 {
    const Abi = struct {
        extern fn ra8_fs_read(file: *anyopaque, buf: [*]u8, len: u32, out_got: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_read(file, buf, len, out_got));
}
inline fn ra8_fs_close(file: *anyopaque) u32 {
    const Abi = struct {
        extern fn ra8_fs_close(file: *anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_close(file));
}
inline fn epub_open_streamed_fs(mount: *anyopaque, path: [*:0]const u8, io: *sh.EpubStreamFsCtx, out_book: *sh.EpubBook) u32 {
    const Abi = struct {
        extern fn epub_open_streamed_fs(mount: *anyopaque, path: [*:0]const u8, io: *sh.EpubStreamFsCtx, out_book: *sh.EpubBook) callconv(.c) u16;
    };
    return @intCast(Abi.epub_open_streamed_fs(mount, path, io, out_book));
}
inline fn epub_close_streamed_fs(io: *sh.EpubStreamFsCtx, book: *sh.EpubBook) u32 {
    const Abi = struct {
        extern fn epub_close_streamed_fs(io: *sh.EpubStreamFsCtx, book: *sh.EpubBook) callconv(.c) u16;
    };
    return @intCast(Abi.epub_close_streamed_fs(io, book));
}

fn asciiLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + ('a' - 'A') else c;
}

fn extMatch(name: []const u8, ext: []const u8) bool {
    if (name.len <= ext.len) return false;
    const off = name.len - ext.len;
    for (ext, 0..) |ec, i| {
        if (asciiLower(name[off + i]) != asciiLower(ec)) return false;
    }
    return true;
}

fn shBookClassify(name: [*:0]const u8) ?sh.ShBookFmt {
    const slice = name[0..sh.cStrLen(name)];
    if (extMatch(slice, ".rabook") or extMatch(slice, ".rbk")) return .rabook;
    if (extMatch(slice, ".epub") or extMatch(slice, ".epb")) return .epub;
    if (extMatch(slice, ".cbz")) return .cbz;
    if (extMatch(slice, ".cbr")) return .cbr;
    if (extMatch(slice, ".cbt")) return .cbt;
    return null;
}

fn shSdSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) u32 {
    const p: *const u32 = @ptrCast(@alignCast(ctx orelse return sh.k_ra8_err_null_ptr));
    return ra8_sci_spi_set_clock(k_sd_spi_chan, hz, p.*);
}

fn shSdCs(_: ?*anyopaque, asserted: bool) callconv(.c) u32 {
    return ra8_board_pmod2_spi_cs_set(asserted);
}

fn shSdXfer(_: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u32 {
    return ra8_sci_spi_xfer(k_sd_spi_chan, tx, rx, len);
}

fn shSdBusInit() u32 {
    if (ra8_board_pmod2_spi_bus_init() != sh.k_ra8_ok) return sh.k_ra8_err_invalid_arg;
    const cfg: sh.Ra8SciSpiCfg = .{
        .baud_hz = sh.k_ra8_sdmmc_spi_clock_init_hz,
        .pclk_hz = s_pclka_hz,
        .mode = sh.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    return ra8_sci_spi_init(k_sd_spi_chan, &cfg);
}

pub fn shSdMount() bool {
    const spi_block: sh.FwClockModule = .{ .kind = sh.k_fw_clock_module_uart, .index = k_sd_spi_module_index };
    if (fw_clock_rate_for(ra8_board_clock(), spi_block, &s_pclka_hz) != sh.k_ra8_ok) return false;
    if (shSdBusInit() != sh.k_ra8_ok) return false;
    const transport: sh.Ra8SdmmcSpiTransport = .{
        .set_clock = shSdSetClock,
        .cs = shSdCs,
        .xfer = shSdXfer,
        .ctx = &s_pclka_hz,
    };
    if (ra8_sdmmc_spi_init(&transport) != sh.k_ra8_ok) return false;
    if (ra8_sdmmc_spi_bind_fs_backend(&s_backend) != sh.k_ra8_ok) return false;
    return ra8_fs_mount(&s_backend, &s_mount) == sh.k_ra8_ok;
}

fn shSdListdirCb(name: [*:0]const u8, attr: u8, size: u64, _: ?*anyopaque) callconv(.c) void {
    const skip = sh.k_ra8_fs_attr_directory | sh.k_ra8_fs_attr_volume_id;
    if ((attr & skip) != 0 or size > 0xFFFFFFFF) return;
    const fmt = shBookClassify(name) orelse return;
    if (sh.cStrLen(name) >= sh.k_sh_name_cap or sh.g_sh.book_count >= sh.k_sh_max_books) return;

    const e = &sh.g_sh.entry[sh.g_sh.book_count];
    e.* = .{};
    e.from_sd = true;
    e.fmt = fmt;
    e.blob_len = @intCast(size);
    sh.cStrCopy(&e.sd_name, name);
    sh.cStrCopy(&e.title, name);
    sh.cStrCopy(&e.author, "SD card -- tap to load");
    sh.g_sh.book_count += 1;
}

pub fn shSdScan() void {
    const m = s_mount orelse return;
    _ = ra8_fs_listdir(m, "/", shSdListdirCb, null);
}

pub fn shSdBookOpen(name: [*:0]const u8, out_len: *u32) bool {
    shSdBookClose();
    const m = s_mount orelse return false;
    if (ra8_fs_open(m, name, sh.k_ra8_fs_mode_read, &s_book) != sh.k_ra8_ok) {
        s_book = null;
        return false;
    }
    const f = s_book orelse return false;
    var size: u64 = 0;
    if (ra8_fs_size(f, &size) != sh.k_ra8_ok or size == 0 or size > 0xFFFFFFFF) {
        shSdBookClose();
        return false;
    }
    out_len.* = @intCast(size);
    return true;
}

pub fn shSdBookRead(_: ?*anyopaque, offset: u64, buf: [*]u8, len: u32) callconv(.c) u32 {
    const f = s_book orelse return sh.k_ra8_err_invalid_state;
    if (offset > 0xFFFFFFFF) return sh.k_ra8_err_out_of_range;
    const err = ra8_fs_seek(f, @intCast(offset));
    if (err != sh.k_ra8_ok) return err;
    var got: u32 = 0;
    const rerr = ra8_fs_read(f, buf, len, &got);
    if (rerr != sh.k_ra8_ok) return rerr;
    if (got != len) return sh.k_ra8_err_out_of_range;
    return sh.k_ra8_ok;
}

pub fn shSdComicRead(_: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    const b = buf orelse return 0;
    const f = s_book orelse return 0;
    if (offset > 0xFFFFFFFF) return 0;
    const want: u32 = if (len > 0xFFFFFFFF) 0xFFFFFFFF else @intCast(len);
    if (ra8_fs_seek(f, @intCast(offset)) != sh.k_ra8_ok) return 0;
    var got: u32 = 0;
    if (ra8_fs_read(f, @ptrCast(b), want, &got) != sh.k_ra8_ok) return 0;
    return got;
}

pub fn shSdBookClose() void {
    if (s_book) |f| {
        _ = ra8_fs_close(f);
        s_book = null;
    }
}

pub fn shSdOpenEpub(name: [*:0]const u8, out_book: *sh.EpubBook) bool {
    const m = s_mount orelse return false;
    return epub_open_streamed_fs(m, name, &s_epub_io, out_book) == sh.k_ra8_ok;
}

pub fn shSdCloseEpub(book: *sh.EpubBook) void {
    _ = epub_close_streamed_fs(&s_epub_io, book);
}
