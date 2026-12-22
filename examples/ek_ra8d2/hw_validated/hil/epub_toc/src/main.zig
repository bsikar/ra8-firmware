//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-silicon HIL: EPUB2 NCX + EPUB3 nav TOC parsing + fallback on SD.

const fixture = @import("fixture.zig");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_fs_mode_read: c_int = 0;
const k_ra8_fs_type_fat32: u8 = 32;
const k_ra8_spi_mode_0: u8 = 0;
const k_ra8_sdmmc_spi_clock_init_hz: u32 = 400000;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_pmod2: u8 = 0;

const k_etoc_uart_baud: u32 = 115200;
const k_etoc_spi_chan: u8 = 0;
const k_etoc_expect_chap: u16 = 2;
const k_etoc_ncx_kind: u32 = 1;
const k_etoc_ncx_count: u32 = 2;
const k_etoc_ncx_crc: u32 = 0xDBC4EA24;
const k_etoc_nav_kind: u32 = 2;
const k_etoc_nav_count: u32 = 3;
const k_etoc_nav_crc: u32 = 0x4CC9A9C1;
const k_etoc_bad_kind: u8 = 0;
const k_etoc_entry0: u32 = 0;
const k_etoc_no_chap: u16 = 0xFFFF;
const k_etoc_kind_unset: u8 = 0xFF;
const k_etoc_title_max: usize = 256;
const k_etoc_crc_init: u32 = 0xFFFFFFFF;
const k_etoc_crc_poly: u32 = 0xEDB88320;
const k_etoc_crc_bits: u32 = 8;
const k_etoc_frame_ms: u32 = 100;

const k_etoc_err_init: u32 = 1;
const k_etoc_err_card: u32 = 2;
const k_etoc_err_mount: u32 = 3;
const k_etoc_err_prov: u32 = 4;
const k_etoc_err_ncx: u32 = 5;
const k_etoc_err_nav: u32 = 6;
const k_etoc_err_bad: u32 = 7;

const k_etoc_path_ncx: [*:0]const u8 = "TOCNCX.EPB";
const k_etoc_path_nav: [*:0]const u8 = "TOCNAV.EPB";
const k_etoc_path_bad: [*:0]const u8 = "TOCBAD.EPB";

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
const fw_clock_module_t = extern struct { kind: u8, index: u8 };
const ra8_sci_spi_cfg_t = extern struct { baud_hz: u32, pclk_hz: u32, mode: u8, lsb_first: bool };
const ra8_sdmmc_spi_transport_t = extern struct {
    set_clock: ?*const fn (?*anyopaque, u32) callconv(.c) ra8_err_t,
    cs: ?*const fn (?*anyopaque, bool) callconv(.c) ra8_err_t,
    xfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u32) callconv(.c) ra8_err_t,
    ctx: ?*anyopaque,
};
const ra8_fs_backend_t = extern struct { raw: [20]u8 align(4) = @splat(0) };
const ra8_fs_format_opts_t = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};
const ra8_fs_mount_t = opaque {};
const ra8_fs_file_t = opaque {};
const epub_stream_fs_ctx_t = extern struct { file: ?*ra8_fs_file_t = null };
const epub_book_t = extern struct { raw: [233424]u8 align(8) = @splat(0) };
const epub_toc_entry_t = extern struct {
    title: [128]u8 = @splat(0),
    href: [192]u8 = @splat(0),
    depth: u8 = 0,
};

comptime {
    if (@sizeOf(epub_toc_entry_t) != 321 or @alignOf(epub_toc_entry_t) != 1) @compileError("toc_entry");
    if (@sizeOf(epub_book_t) != 233424) @compileError("epub_book_t");
}

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_board_clock() callconv(.c) *const anyopaque;
extern fn fw_clock_rate_for(clk: *const anyopaque, module: fw_clock_module_t, out_hz: *u32) callconv(.c) ra8_err_t;
inline fn ra8_board_pmod2_spi_bus_init() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_pmod2_spi_bus_init() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_pmod2_spi_bus_init());
}
inline fn ra8_board_pmod2_spi_cs_set(asserted: bool) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_pmod2_spi_cs_set(asserted: bool) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_pmod2_spi_cs_set(asserted));
}
inline fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(msg, len));
}
extern fn ra8_sci_spi_init(channel: u8, cfg: *const ra8_sci_spi_cfg_t) callconv(.c) ra8_err_t;
extern fn ra8_sci_spi_set_clock(channel: u8, hz: u32, pclk_hz: u32) callconv(.c) ra8_err_t;
extern fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) ra8_err_t;
extern fn ra8_sdmmc_spi_init(transport: *const ra8_sdmmc_spi_transport_t) callconv(.c) ra8_err_t;
extern fn ra8_sdmmc_spi_bind_fs_backend(out: *ra8_fs_backend_t) callconv(.c) ra8_err_t;
extern fn ra8_fs_mount(backend: *const ra8_fs_backend_t, out_mount: *?*ra8_fs_mount_t) callconv(.c) ra8_err_t;
extern fn ra8_fs_format(backend: *const ra8_fs_backend_t, opts: *const ra8_fs_format_opts_t) callconv(.c) ra8_err_t;
extern fn ra8_fs_open(mount: *ra8_fs_mount_t, path: [*:0]const u8, mode: c_int, out_file: *?*ra8_fs_file_t) callconv(.c) ra8_err_t;
extern fn ra8_fs_close(file: *ra8_fs_file_t) callconv(.c) ra8_err_t;
extern fn ra8_fs_write_file(mount: *ra8_fs_mount_t, path: [*:0]const u8, data: [*]const u8, len: u32) callconv(.c) ra8_err_t;
extern fn epub_open_streamed_fs(mount: *ra8_fs_mount_t, path: [*:0]const u8, io: *epub_stream_fs_ctx_t, out_book: *epub_book_t) callconv(.c) ra8_err_t;
extern fn epub_close_streamed_fs(io: *epub_stream_fs_ctx_t, book: *epub_book_t) callconv(.c) ra8_err_t;
extern fn epub_get_toc_kind(book: *const epub_book_t, out_kind: *u8) callconv(.c) ra8_err_t;
extern fn epub_get_toc_count(book: *const epub_book_t, out_count: *u16) callconv(.c) ra8_err_t;
extern fn epub_get_toc_entry(book: *const epub_book_t, index: u16, out_entry: *epub_toc_entry_t) callconv(.c) ra8_err_t;
extern fn epub_toc_entry_to_chapter(book: *const epub_book_t, index: u16, out_chap: *u16) callconv(.c) ra8_err_t;
extern fn epub_get_chapter_count(book: *const epub_book_t, out_count: *u16) callconv(.c) ra8_err_t;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_etoc_err: u32 = 0;
pub export var g_etoc_ncx_kind: u32 = 0;
pub export var g_etoc_ncx_n: u32 = 0;
pub export var g_etoc_ncx_e0crc: u32 = 0;
pub export var g_etoc_ncx_ch0: u32 = 0;
pub export var g_etoc_nav_kind: u32 = 0;
pub export var g_etoc_nav_n: u32 = 0;
pub export var g_etoc_nav_e0crc: u32 = 0;
pub export var g_etoc_nav_ch0: u32 = 0;
pub export var g_etoc_bad_kind: u32 = 0;
pub export var g_etoc_bad_chap: u32 = 0;
pub export var g_etoc_heartbeat: u32 = 0;

var s_book: epub_book_t = .{};
var s_epub_io: epub_stream_fs_ctx_t = .{};
var s_backend: ra8_fs_backend_t = .{};

const k_msg_boot = "epub-toc-hil: boot\r\n";
const k_msg_cardok = "epub-toc-hil: card ready\r\n";
const k_msg_finit = "toc-hil: FAIL init\r\n";
const k_msg_fcard = "toc-hil: FAIL card\r\n";
const k_msg_fmount = "toc-hil: FAIL mount\r\n";
const k_msg_fprov = "toc-hil: FAIL provision\r\n";
const k_msg_fncx = "toc-hil: FAIL ncx\r\n";
const k_msg_fnav = "toc-hil: FAIL nav\r\n";
const k_msg_fbad = "toc-hil: FAIL bad\r\n";
const k_msg_ok = "toc-hil: ncx+nav+fallback PASS\r\n";

fn writeVol(ptr: *u32, val: u32) void {
    @as(*volatile u32, @ptrCast(ptr)).* = val;
}

fn readVol(ptr: *const u32) u32 {
    return @as(*const volatile u32, @ptrCast(ptr)).*;
}

fn etocPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn etocFail(err: u32, msg: []const u8) noreturn {
    writeVol(&g_etoc_err, err);
    etocPrint(msg);
    while (true) {
        asm volatile ("wfi");
    }
}

fn etocCrc32(data: []const u8) u32 {
    var crc: u32 = k_etoc_crc_init;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var bit: u32 = 0;
        while (bit < k_etoc_crc_bits) : (bit += 1) {
            const mask: u32 = if ((crc & 1) != 0) 0xFFFFFFFF else 0;
            crc = (crc >> 1) ^ (k_etoc_crc_poly & mask);
        }
    }
    return ~crc;
}

fn etocTitleCrc(title: []const u8) u32 {
    var len: usize = 0;
    while (len < k_etoc_title_max and len < title.len and title[len] != 0) : (len += 1) {}
    return etocCrc32(title[0..len]);
}

fn etocSpiSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) ra8_err_t {
    const pclka_ptr: *const u32 = @ptrCast(@alignCast(ctx.?));
    return ra8_sci_spi_set_clock(k_etoc_spi_chan, hz, pclka_ptr.*);
}

fn etocSpiCs(_: ?*anyopaque, asserted: bool) callconv(.c) ra8_err_t {
    return ra8_board_pmod2_spi_cs_set(asserted);
}

fn etocSpiXfer(_: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) ra8_err_t {
    return ra8_sci_spi_xfer(k_etoc_spi_chan, tx, rx, len);
}

fn etocSetupOrHalt(out_pclka_hz: *u32) void {
    var pclka_hz: u32 = 0;
    const bringup_cfg: ra8_board_bringup_cfg_t = .{ .console_baud = k_etoc_uart_baud };
    var bringup_out: ra8_board_bringup_out_t = .{};
    const spi_module: fw_clock_module_t = .{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_pmod2,
    };
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok or
        fw_clock_rate_for(ra8_board_clock(), spi_module, &pclka_hz) != k_ra8_ok)
    {
        etocFail(k_etoc_err_init, k_msg_finit);
    }
    if (ra8_board_pmod2_spi_bus_init() != k_ra8_ok) {
        etocFail(k_etoc_err_init, k_msg_finit);
    }
    const spi_cfg: ra8_sci_spi_cfg_t = .{
        .baud_hz = k_ra8_sdmmc_spi_clock_init_hz,
        .pclk_hz = pclka_hz,
        .mode = k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    if (ra8_sci_spi_init(k_etoc_spi_chan, &spi_cfg) != k_ra8_ok) {
        etocFail(k_etoc_err_init, k_msg_finit);
    }
    out_pclka_hz.* = pclka_hz;
}

fn etocInitCardOrHalt(pclka_hz: *u32) void {
    const transport: ra8_sdmmc_spi_transport_t = .{
        .set_clock = etocSpiSetClock,
        .cs = etocSpiCs,
        .xfer = etocSpiXfer,
        .ctx = pclka_hz,
    };
    if (ra8_sdmmc_spi_init(&transport) != k_ra8_ok) {
        etocFail(k_etoc_err_card, k_msg_fcard);
    }
    etocPrint(k_msg_cardok);
}

fn etocMountOrHalt() *ra8_fs_mount_t {
    if (ra8_sdmmc_spi_bind_fs_backend(&s_backend) != k_ra8_ok) {
        etocFail(k_etoc_err_mount, k_msg_fmount);
    }
    var mount: ?*ra8_fs_mount_t = null;
    if (ra8_fs_mount(&s_backend, &mount) != k_ra8_ok) {
        const opts: ra8_fs_format_opts_t = .{
            .type = k_ra8_fs_type_fat32,
            .label = "RATOC",
        };
        if (ra8_fs_format(&s_backend, &opts) != k_ra8_ok or
            ra8_fs_mount(&s_backend, &mount) != k_ra8_ok)
        {
            etocFail(k_etoc_err_mount, k_msg_fmount);
        }
    }
    return mount.?;
}

fn etocWriteIfAbsent(mount: *ra8_fs_mount_t, path: [*:0]const u8, data: []const u8) void {
    var file: ?*ra8_fs_file_t = null;
    if (ra8_fs_open(mount, path, k_ra8_fs_mode_read, &file) == k_ra8_ok) {
        if (file) |f| _ = ra8_fs_close(f);
        return;
    }
    if (ra8_fs_write_file(mount, path, data.ptr, @intCast(data.len)) != k_ra8_ok) {
        etocFail(k_etoc_err_prov, k_msg_fprov);
    }
}

fn etocReadToc(
    mount: *ra8_fs_mount_t,
    path: [*:0]const u8,
    stage: u32,
    fmsg: []const u8,
    kind_out: *u32,
    count_out: *u32,
    e0crc_out: *u32,
    ch0_out: *u32,
) void {
    if (epub_open_streamed_fs(mount, path, &s_epub_io, &s_book) != k_ra8_ok) {
        etocFail(stage, fmsg);
    }
    var k: u8 = 0;
    var n: u16 = 0;
    if (epub_get_toc_kind(&s_book, &k) != k_ra8_ok or
        epub_get_toc_count(&s_book, &n) != k_ra8_ok)
    {
        etocFail(stage, fmsg);
    }
    writeVol(kind_out, k);
    writeVol(count_out, n);
    writeVol(e0crc_out, 0);
    writeVol(ch0_out, k_etoc_no_chap);
    if (n > 0) {
        var entry: epub_toc_entry_t = .{};
        var chap: u16 = k_etoc_no_chap;
        if (epub_get_toc_entry(&s_book, 0, &entry) != k_ra8_ok or
            epub_toc_entry_to_chapter(&s_book, 0, &chap) != k_ra8_ok)
        {
            etocFail(stage, fmsg);
        }
        writeVol(e0crc_out, etocTitleCrc(&entry.title));
        writeVol(ch0_out, chap);
    }
    _ = epub_close_streamed_fs(&s_epub_io, &s_book);
}

fn etocCheckNcx(mount: *ra8_fs_mount_t) void {
    etocReadToc(mount, k_etoc_path_ncx, k_etoc_err_ncx, k_msg_fncx, &g_etoc_ncx_kind, &g_etoc_ncx_n, &g_etoc_ncx_e0crc, &g_etoc_ncx_ch0);
    if (readVol(&g_etoc_ncx_kind) != k_etoc_ncx_kind or
        readVol(&g_etoc_ncx_n) != k_etoc_ncx_count or
        readVol(&g_etoc_ncx_e0crc) != k_etoc_ncx_crc or
        readVol(&g_etoc_ncx_ch0) != k_etoc_entry0)
    {
        etocFail(k_etoc_err_ncx, k_msg_fncx);
    }
}

fn etocCheckNav(mount: *ra8_fs_mount_t) void {
    etocReadToc(mount, k_etoc_path_nav, k_etoc_err_nav, k_msg_fnav, &g_etoc_nav_kind, &g_etoc_nav_n, &g_etoc_nav_e0crc, &g_etoc_nav_ch0);
    if (readVol(&g_etoc_nav_kind) != k_etoc_nav_kind or
        readVol(&g_etoc_nav_n) != k_etoc_nav_count or
        readVol(&g_etoc_nav_e0crc) != k_etoc_nav_crc or
        readVol(&g_etoc_nav_ch0) != k_etoc_entry0)
    {
        etocFail(k_etoc_err_nav, k_msg_fnav);
    }
}

fn etocCheckBad(mount: *ra8_fs_mount_t) void {
    if (epub_open_streamed_fs(mount, k_etoc_path_bad, &s_epub_io, &s_book) != k_ra8_ok) {
        etocFail(k_etoc_err_bad, k_msg_fbad);
    }
    var kind: u8 = k_etoc_kind_unset;
    var chap: u16 = 0;
    if (epub_get_toc_kind(&s_book, &kind) != k_ra8_ok or
        epub_get_chapter_count(&s_book, &chap) != k_ra8_ok)
    {
        etocFail(k_etoc_err_bad, k_msg_fbad);
    }
    writeVol(&g_etoc_bad_kind, kind);
    writeVol(&g_etoc_bad_chap, chap);
    if (kind != k_etoc_bad_kind or chap != k_etoc_expect_chap) {
        etocFail(k_etoc_err_bad, k_msg_fbad);
    }
    _ = epub_close_streamed_fs(&s_epub_io, &s_book);
}

pub fn main() void {
    var pclka_hz: u32 = 0;
    etocSetupOrHalt(&pclka_hz);
    ra8_isr_globals_enable();
    ra8_log_init();
    etocPrint(k_msg_boot);

    etocInitCardOrHalt(&pclka_hz);
    const mount = etocMountOrHalt();
    etocWriteIfAbsent(mount, k_etoc_path_ncx, &fixture.k_etoc_ncx);
    etocWriteIfAbsent(mount, k_etoc_path_nav, &fixture.k_etoc_nav);
    etocWriteIfAbsent(mount, k_etoc_path_bad, &fixture.k_etoc_bad);

    etocCheckNcx(mount);
    etocCheckNav(mount);
    etocCheckBad(mount);

    etocPrint(k_msg_ok);

    while (true) {
        ra8_delay_ms(k_etoc_frame_ms);
        writeVol(&g_etoc_heartbeat, readVol(&g_etoc_heartbeat) + 1);
    }
}
