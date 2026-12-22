//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-silicon HIL: open + parse a real .epub from SD via fw_fs.

const fixture = @import("fixture.zig");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_fs_mode_read: c_int = 0;
const k_ra8_fs_type_fat32: u8 = 32;
const k_ra8_spi_mode_0: u8 = 0;
const k_ra8_sdmmc_spi_clock_init_hz: u32 = 400000;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_pmod2: u8 = 0;

const k_eoh_uart_baud: u32 = 115200;
const k_eoh_spi_chan: u8 = 0;
const k_eoh_expect_chap: u16 = 2;
const k_eoh_expect_crc: u32 = 0xCF23AEEE;
const k_eoh_chap_cap: usize = 4096;
const k_eoh_crc_init: u32 = 0xFFFFFFFF;
const k_eoh_crc_poly: u32 = 0xEDB88320;
const k_eoh_crc_bits: u32 = 8;
const k_eoh_hex_nibbles: u32 = 8;
const k_eoh_nibble_bits: u5 = 4;
const k_eoh_nibble_mask: u32 = 0x0F;
const k_eoh_dec_ten: u32 = 10;
const k_eoh_frame_ms: u32 = 100;

const k_eoh_err_init: u32 = 1;
const k_eoh_err_card: u32 = 2;
const k_eoh_err_mount: u32 = 3;
const k_eoh_err_prov: u32 = 4;
const k_eoh_err_open: u32 = 5;
const k_eoh_err_chap: u32 = 6;
const k_eoh_err_load: u32 = 7;
const k_eoh_err_crc: u32 = 8;
const k_eoh_err_meta: u32 = 9;

const k_eoh_book_path: [*:0]const u8 = "BOOK.EPB";

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
const fw_clock_module_t = extern struct {
    kind: u8,
    index: u8,
};
const ra8_sci_spi_cfg_t = extern struct {
    baud_hz: u32,
    pclk_hz: u32,
    mode: u8,
    lsb_first: bool,
};
const ra8_sdmmc_spi_transport_t = extern struct {
    set_clock: ?*const fn (?*anyopaque, u32) callconv(.c) ra8_err_t,
    cs: ?*const fn (?*anyopaque, bool) callconv(.c) ra8_err_t,
    xfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u32) callconv(.c) ra8_err_t,
    ctx: ?*anyopaque,
};
const ra8_fs_backend_t = extern struct {
    raw: [20]u8 align(4) = @splat(0),
};
const ra8_fs_format_opts_t = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};
const ra8_fs_mount_t = opaque {};
const ra8_fs_file_t = opaque {};
const epub_stream_fs_ctx_t = extern struct {
    file: ?*ra8_fs_file_t = null,
};
const epub_book_t = extern struct {
    raw: [233424]u8 align(8) = @splat(0),
};
const epub_metadata_t = extern struct {
    title: ?[*:0]const u8 = null,
    author: ?[*:0]const u8 = null,
    language: ?[*:0]const u8 = null,
    identifier: ?[*:0]const u8 = null,
};

comptime {
    if (@sizeOf(fw_clock_module_t) != 2) @compileError("fw_clock_module_t");
    if (@sizeOf(ra8_sci_spi_cfg_t) != 12) @compileError("ra8_sci_spi_cfg_t");
    if (@sizeOf(ra8_sdmmc_spi_transport_t) != 16) @compileError("transport");
    if (@sizeOf(ra8_fs_format_opts_t) != 12) @compileError("format_opts");
    if (@sizeOf(epub_stream_fs_ctx_t) != 4) @compileError("epub_stream_fs_ctx_t");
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
extern fn epub_get_chapter_count(book: *const epub_book_t, out_count: *u16) callconv(.c) ra8_err_t;
extern fn epub_load_chapter(book: *epub_book_t, chapter: u16, buf: [*]u8, cap: usize, out_len: *usize) callconv(.c) ra8_err_t;
extern fn epub_get_metadata(book: *const epub_book_t, out_meta: *epub_metadata_t) callconv(.c) ra8_err_t;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_eoh_err: u32 = 0;
pub export var g_eoh_chapters: u32 = 0;
pub export var g_eoh_crc: u32 = 0;
pub export var g_eoh_heartbeat: u32 = 0;

var s_book: epub_book_t = .{};
var s_epub_io: epub_stream_fs_ctx_t = .{};
var s_chapter: [k_eoh_chap_cap]u8 = @splat(0);
var s_backend: ra8_fs_backend_t = .{};

const k_msg_boot = "epub-open-hil: boot\r\n";
const k_msg_cardok = "epub-open-hil: card ready\r\n";
const k_msg_finit = "epub-hil: FAIL init\r\n";
const k_msg_fcard = "epub-hil: FAIL card\r\n";
const k_msg_fmount = "epub-hil: FAIL mount\r\n";
const k_msg_fprov = "epub-hil: FAIL provision\r\n";
const k_msg_fopen = "epub-hil: FAIL open\r\n";
const k_msg_fchap = "epub-hil: FAIL chapters\r\n";
const k_msg_fload = "epub-hil: FAIL load\r\n";
const k_msg_fcrc = "epub-hil: FAIL crc\r\n";
const k_msg_fmeta = "epub-hil: FAIL meta\r\n";
const k_msg_pre = "epub-hil: chapters=";
const k_msg_crc = " ch0_crc=";
const k_msg_ok = " PASS\r\n";

fn writeVol(ptr: *u32, val: u32) void {
    @as(*volatile u32, @ptrCast(ptr)).* = val;
}

fn eohPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn eohFail(err: u32, msg: []const u8) noreturn {
    writeVol(&g_eoh_err, err);
    eohPrint(msg);
    while (true) {
        asm volatile ("wfi");
    }
}

fn eohCrc32(data: []const u8) u32 {
    var crc: u32 = k_eoh_crc_init;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var bit: u32 = 0;
        while (bit < k_eoh_crc_bits) : (bit += 1) {
            const mask: u32 = if ((crc & 1) != 0) 0xFFFFFFFF else 0;
            crc = (crc >> 1) ^ (k_eoh_crc_poly & mask);
        }
    }
    return ~crc;
}

fn eohPrintHex(value: u32) void {
    var buf: [k_eoh_hex_nibbles]u8 = undefined;
    var i: u32 = 0;
    while (i < k_eoh_hex_nibbles) : (i += 1) {
        const shift: u5 = @intCast((k_eoh_hex_nibbles - 1 - i) * k_eoh_nibble_bits);
        const nib: u8 = @intCast((value >> shift) & k_eoh_nibble_mask);
        buf[i] = if (nib < k_eoh_dec_ten) ('0' + nib) else ('A' + (nib - @as(u8, k_eoh_dec_ten)));
    }
    eohPrint(&buf);
}

fn eohPrintUint(value_in: u32) void {
    var value = value_in;
    var buf: [k_eoh_dec_ten]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_eoh_dec_ten) {
        buf[n] = @intCast('0' + (value % k_eoh_dec_ten));
        n += 1;
        value /= k_eoh_dec_ten;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        eohPrint(buf[n - 1 - i ..][0..1]);
    }
}

fn eohSpiSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) ra8_err_t {
    const pclka_ptr: *const u32 = @ptrCast(@alignCast(ctx.?));
    return ra8_sci_spi_set_clock(k_eoh_spi_chan, hz, pclka_ptr.*);
}

fn eohSpiCs(_: ?*anyopaque, asserted: bool) callconv(.c) ra8_err_t {
    return ra8_board_pmod2_spi_cs_set(asserted);
}

fn eohSpiXfer(_: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) ra8_err_t {
    return ra8_sci_spi_xfer(k_eoh_spi_chan, tx, rx, len);
}

fn eohSetupOrHalt(out_pclka_hz: *u32) void {
    var pclka_hz: u32 = 0;
    const bringup_cfg: ra8_board_bringup_cfg_t = .{ .console_baud = k_eoh_uart_baud };
    var bringup_out: ra8_board_bringup_out_t = .{};
    const spi_module: fw_clock_module_t = .{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_pmod2,
    };
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok or
        fw_clock_rate_for(ra8_board_clock(), spi_module, &pclka_hz) != k_ra8_ok)
    {
        eohFail(k_eoh_err_init, k_msg_finit);
    }
    if (ra8_board_pmod2_spi_bus_init() != k_ra8_ok) {
        eohFail(k_eoh_err_init, k_msg_finit);
    }
    const spi_cfg: ra8_sci_spi_cfg_t = .{
        .baud_hz = k_ra8_sdmmc_spi_clock_init_hz,
        .pclk_hz = pclka_hz,
        .mode = k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    if (ra8_sci_spi_init(k_eoh_spi_chan, &spi_cfg) != k_ra8_ok) {
        eohFail(k_eoh_err_init, k_msg_finit);
    }
    out_pclka_hz.* = pclka_hz;
}

fn eohInitCardOrHalt(pclka_hz: *u32) void {
    const transport: ra8_sdmmc_spi_transport_t = .{
        .set_clock = eohSpiSetClock,
        .cs = eohSpiCs,
        .xfer = eohSpiXfer,
        .ctx = pclka_hz,
    };
    if (ra8_sdmmc_spi_init(&transport) != k_ra8_ok) {
        eohFail(k_eoh_err_card, k_msg_fcard);
    }
    eohPrint(k_msg_cardok);
}

fn eohMountOrHalt() *ra8_fs_mount_t {
    if (ra8_sdmmc_spi_bind_fs_backend(&s_backend) != k_ra8_ok) {
        eohFail(k_eoh_err_mount, k_msg_fmount);
    }
    var mount: ?*ra8_fs_mount_t = null;
    if (ra8_fs_mount(&s_backend, &mount) != k_ra8_ok) {
        const opts: ra8_fs_format_opts_t = .{
            .type = k_ra8_fs_type_fat32,
            .label = "RAEPUB",
        };
        if (ra8_fs_format(&s_backend, &opts) != k_ra8_ok or
            ra8_fs_mount(&s_backend, &mount) != k_ra8_ok)
        {
            eohFail(k_eoh_err_mount, k_msg_fmount);
        }
    }
    return mount.?;
}

fn eohProvisionOrHalt(mount: *ra8_fs_mount_t) void {
    var file: ?*ra8_fs_file_t = null;
    if (ra8_fs_open(mount, k_eoh_book_path, k_ra8_fs_mode_read, &file) == k_ra8_ok) {
        if (file) |f| _ = ra8_fs_close(f);
        return;
    }
    if (ra8_fs_write_file(mount, k_eoh_book_path, &fixture.k_epub_fixture, fixture.k_epub_fixture.len) != k_ra8_ok) {
        eohFail(k_eoh_err_prov, k_msg_fprov);
    }
}

fn eohParseOrHalt(mount: *ra8_fs_mount_t, out_crc: *u32) u16 {
    if (epub_open_streamed_fs(mount, k_eoh_book_path, &s_epub_io, &s_book) != k_ra8_ok) {
        eohFail(k_eoh_err_open, k_msg_fopen);
    }
    var chapters: u16 = 0;
    if (epub_get_chapter_count(&s_book, &chapters) != k_ra8_ok or chapters != k_eoh_expect_chap) {
        eohFail(k_eoh_err_chap, k_msg_fchap);
    }
    var got: usize = 0;
    if (epub_load_chapter(&s_book, 0, &s_chapter, s_chapter.len, &got) != k_ra8_ok or got == 0) {
        eohFail(k_eoh_err_load, k_msg_fload);
    }
    const crc = eohCrc32(s_chapter[0..got]);
    if (crc != k_eoh_expect_crc) {
        eohFail(k_eoh_err_crc, k_msg_fcrc);
    }
    var meta: epub_metadata_t = .{};
    if (epub_get_metadata(&s_book, &meta) != k_ra8_ok or meta.title == null or meta.title.?[0] == 0) {
        eohFail(k_eoh_err_meta, k_msg_fmeta);
    }
    out_crc.* = crc;
    return chapters;
}

pub fn main() void {
    var pclka_hz: u32 = 0;
    eohSetupOrHalt(&pclka_hz);
    ra8_isr_globals_enable();
    ra8_log_init();
    eohPrint(k_msg_boot);

    eohInitCardOrHalt(&pclka_hz);
    const mount = eohMountOrHalt();
    eohProvisionOrHalt(mount);

    var ch0_crc: u32 = 0;
    const chapters = eohParseOrHalt(mount, &ch0_crc);

    writeVol(&g_eoh_chapters, chapters);
    writeVol(&g_eoh_crc, ch0_crc);

    eohPrint(k_msg_pre);
    eohPrintUint(chapters);
    eohPrint(k_msg_crc);
    eohPrintHex(ch0_crc);
    eohPrint(k_msg_ok);

    while (true) {
        ra8_delay_ms(k_eoh_frame_ms);
        const hb = @as(*volatile u32, @ptrCast(&g_eoh_heartbeat)).*;
        writeVol(&g_eoh_heartbeat, hb + 1);
    }
}
