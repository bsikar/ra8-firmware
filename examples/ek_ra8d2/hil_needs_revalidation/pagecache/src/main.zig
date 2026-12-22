//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-silicon HIL: reflow pagination-cache round-trip on SD.

const std = @import("std");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_state: ra8_err_t = 0x104;
const k_ra8_fs_mode_read: c_int = 0;
const k_ra8_fs_type_fat32: u8 = 32;
const k_ra8_spi_mode_0: u8 = 0;
const k_ra8_sdmmc_spi_clock_init_hz: u32 = 400000;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_pmod2: u8 = 0;

const k_pc_uart_baud: u32 = 115200;
const k_pc_spi_chan: u8 = 0;
const k_pc_font_cap: usize = 81920;
const k_pc_blob_cap: usize = 16384;
const k_pc_view_w: u16 = 600;
const k_pc_view_h: u16 = 800;
const k_pc_font_px: u16 = 18;
const k_pc_font_px_alt: u16 = 24;
const k_pc_ink_argb: u32 = 0xFF101010;
const k_pc_link_argb: u32 = 0xFF2A52BE;
const k_pc_crc_init: u32 = 0xFFFFFFFF;
const k_pc_crc_poly: u32 = 0xEDB88320;
const k_pc_crc_bits: u32 = 8;
const k_pc_frame_ms: u32 = 100;

const k_pc_err_init: u32 = 1;
const k_pc_err_card: u32 = 2;
const k_pc_err_mount: u32 = 3;
const k_pc_err_font: u32 = 4;
const k_pc_err_layout: u32 = 5;
const k_pc_err_ser: u32 = 6;
const k_pc_err_persist: u32 = 7;
const k_pc_err_readback: u32 = 8;
const k_pc_err_load: u32 = 9;
const k_pc_err_crc: u32 = 10;
const k_pc_err_invalid: u32 = 11;

const s_pc_font_path: [*:0]const u8 = "FONT.OTF";
const s_pc_cache_path: [*:0]const u8 = "PCACHE.BIN";
const s_pc_body =
    "<html><body><h1>Cache</h1>" ++
    "<p>Pagination cache round-trip on silicon.</p>" ++
    "<p>Second paragraph for the break engine.</p></body></html>";

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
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
const reflow_t = extern struct { raw: [836512]u8 align(4) = @splat(0) };

comptime {
    if (@sizeOf(reflow_t) != 836512) @compileError("reflow_t");
}

extern const g_ra8_font_literata_latin1: [1]u8;
extern const g_ra8_font_literata_latin1_len: c_uint;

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
extern fn ra8_fs_read(file: *ra8_fs_file_t, buf: [*]u8, max_len: u32, got_len: *u32) callconv(.c) ra8_err_t;
extern fn ra8_fs_close(file: *ra8_fs_file_t) callconv(.c) ra8_err_t;
extern fn ra8_fs_write_file(mount: *ra8_fs_mount_t, path: [*:0]const u8, data: [*]const u8, len: u32) callconv(.c) ra8_err_t;
extern fn reflow_init(vw: u16, vh: u16, font_data: [*]const u8, font_len: usize, font_px: u16, body_col: u32, link_col: u32, out_engine: *reflow_t) callconv(.c) ra8_err_t;
extern fn reflow_layout_chapter(e: *reflow_t, html: [*]const u8, len: usize, out_pages: *u32) callconv(.c) ra8_err_t;
extern fn reflow_cache_serialize(e: *const reflow_t, html: [*]const u8, len: usize, buf: [*]u8, cap: usize, out_len: *usize) callconv(.c) ra8_err_t;
extern fn reflow_cache_load(e: *reflow_t, html: [*]const u8, len: usize, buf: [*]const u8, len_bytes: usize) callconv(.c) ra8_err_t;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_pc_err: u32 = 0;
pub export var g_pc_hit: u32 = 0;
pub export var g_pc_crc_match: u32 = 0;
pub export var g_pc_invalidate: u32 = 0;
pub export var g_pc_pages: u32 = 0;
pub export var g_pc_live_crc: u32 = 0;
pub export var g_pc_cache_crc: u32 = 0;
pub export var g_pc_heartbeat: u32 = 0;

var s_font_buf: [k_pc_font_cap]u8 = @splat(0);
var s_engine: reflow_t = .{};
var s_live_blob: [k_pc_blob_cap]u8 = @splat(0);
var s_read_blob: [k_pc_blob_cap]u8 = @splat(0);
var s_reser_blob: [k_pc_blob_cap]u8 = @splat(0);
var s_backend: ra8_fs_backend_t = .{};

const s_msg_boot = "pagecache-hil: boot\r\n";
const s_msg_pass = "pagecache-hil: hit=";
const s_msg_ok = " crc_match=1 invalidate=1 PASS\r\n";

fn writeVol(ptr: *u32, val: u32) void {
    @as(*volatile u32, @ptrCast(ptr)).* = val;
}

fn readVol(ptr: *const u32) u32 {
    return @as(*const volatile u32, @ptrCast(ptr)).*;
}

fn pcPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn pcFail(err: u32) noreturn {
    writeVol(&g_pc_err, err);
    while (true) {
        asm volatile ("wfi");
    }
}

fn pcCrc32(data: []const u8) u32 {
    var crc: u32 = k_pc_crc_init;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var bit: u32 = 0;
        while (bit < k_pc_crc_bits) : (bit += 1) {
            const mask: u32 = if ((crc & 1) != 0) 0xFFFFFFFF else 0;
            crc = (crc >> 1) ^ (k_pc_crc_poly & mask);
        }
    }
    return ~crc;
}

fn pcSpiSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) ra8_err_t {
    const p: *const u32 = @ptrCast(@alignCast(ctx.?));
    return ra8_sci_spi_set_clock(k_pc_spi_chan, hz, p.*);
}

fn pcSpiCs(_: ?*anyopaque, asserted: bool) callconv(.c) ra8_err_t {
    return ra8_board_pmod2_spi_cs_set(asserted);
}

fn pcSpiXfer(_: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) ra8_err_t {
    return ra8_sci_spi_xfer(k_pc_spi_chan, tx, rx, len);
}

fn pcSetupOrHalt(out_pclka_hz: *u32) void {
    var pclka_hz: u32 = 0;
    const bringup_cfg: ra8_board_bringup_cfg_t = .{ .console_baud = k_pc_uart_baud };
    var bringup_out: ra8_board_bringup_out_t = .{};
    const spi_module: fw_clock_module_t = .{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_pmod2,
    };
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok or
        fw_clock_rate_for(ra8_board_clock(), spi_module, &pclka_hz) != k_ra8_ok)
    {
        pcFail(k_pc_err_init);
    }
    if (ra8_board_pmod2_spi_bus_init() != k_ra8_ok) pcFail(k_pc_err_init);
    const spi_cfg: ra8_sci_spi_cfg_t = .{
        .baud_hz = k_ra8_sdmmc_spi_clock_init_hz,
        .pclk_hz = pclka_hz,
        .mode = k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    if (ra8_sci_spi_init(k_pc_spi_chan, &spi_cfg) != k_ra8_ok) pcFail(k_pc_err_init);
    out_pclka_hz.* = pclka_hz;
}

fn pcInitCardOrHalt(pclka_hz: *u32) void {
    const transport: ra8_sdmmc_spi_transport_t = .{
        .set_clock = pcSpiSetClock,
        .cs = pcSpiCs,
        .xfer = pcSpiXfer,
        .ctx = pclka_hz,
    };
    if (ra8_sdmmc_spi_init(&transport) != k_ra8_ok) pcFail(k_pc_err_card);
}

fn pcMountOrHalt() *ra8_fs_mount_t {
    if (ra8_sdmmc_spi_bind_fs_backend(&s_backend) != k_ra8_ok) pcFail(k_pc_err_mount);
    var mount: ?*ra8_fs_mount_t = null;
    if (ra8_fs_mount(&s_backend, &mount) != k_ra8_ok) {
        const opts: ra8_fs_format_opts_t = .{ .type = k_ra8_fs_type_fat32, .label = "RAPCACHE" };
        if (ra8_fs_format(&s_backend, &opts) != k_ra8_ok or
            ra8_fs_mount(&s_backend, &mount) != k_ra8_ok)
        {
            pcFail(k_pc_err_mount);
        }
    }
    return mount.?;
}

fn pcFontOrHalt(mount: *ra8_fs_mount_t, out_len: *u32) void {
    var file: ?*ra8_fs_file_t = null;
    if (ra8_fs_open(mount, s_pc_font_path, k_ra8_fs_mode_read, &file) != k_ra8_ok) {
        if (ra8_fs_write_file(mount, s_pc_font_path, &g_ra8_font_literata_latin1, g_ra8_font_literata_latin1_len) != k_ra8_ok) {
            pcFail(k_pc_err_font);
        }
        if (ra8_fs_open(mount, s_pc_font_path, k_ra8_fs_mode_read, &file) != k_ra8_ok) {
            pcFail(k_pc_err_font);
        }
    }
    var got: u32 = 0;
    if (ra8_fs_read(file.?, &s_font_buf, k_pc_font_cap, &got) != k_ra8_ok or got == 0) {
        _ = ra8_fs_close(file.?);
        pcFail(k_pc_err_font);
    }
    _ = ra8_fs_close(file.?);
    out_len.* = got;
}

fn pcReadCache(mount: *ra8_fs_mount_t, buf: []u8) u32 {
    var file: ?*ra8_fs_file_t = null;
    if (ra8_fs_open(mount, s_pc_cache_path, k_ra8_fs_mode_read, &file) != k_ra8_ok) return 0;
    var got: u32 = 0;
    if (ra8_fs_read(file.?, buf.ptr, @intCast(buf.len), &got) != k_ra8_ok) got = 0;
    _ = ra8_fs_close(file.?);
    return got;
}

fn pcEngineInit(font_px: u16, font_len: u32) bool {
    return reflow_init(k_pc_view_w, k_pc_view_h, &s_font_buf, font_len, font_px, k_pc_ink_argb, k_pc_link_argb, &s_engine) == k_ra8_ok;
}

pub fn main() void {
    var pclka_hz: u32 = 0;
    pcSetupOrHalt(&pclka_hz);
    ra8_isr_globals_enable();
    ra8_log_init();
    pcPrint(s_msg_boot);

    pcInitCardOrHalt(&pclka_hz);
    const mount = pcMountOrHalt();
    writeVol(&g_pc_hit, if (pcReadCache(mount, &s_read_blob) != 0) 1 else 0);

    var font_len: u32 = 0;
    pcFontOrHalt(mount, &font_len);

    if (!pcEngineInit(k_pc_font_px, font_len)) pcFail(k_pc_err_layout);
    var pages: u32 = 0;
    if (reflow_layout_chapter(&s_engine, s_pc_body.ptr, s_pc_body.len, &pages) != k_ra8_ok) pcFail(k_pc_err_layout);
    writeVol(&g_pc_pages, pages);

    var n: usize = 0;
    if (reflow_cache_serialize(&s_engine, s_pc_body.ptr, s_pc_body.len, &s_live_blob, s_live_blob.len, &n) != k_ra8_ok) pcFail(k_pc_err_ser);
    const live_crc = pcCrc32(s_live_blob[0..n]);
    writeVol(&g_pc_live_crc, live_crc);

    if (ra8_fs_write_file(mount, s_pc_cache_path, &s_live_blob, @intCast(n)) != k_ra8_ok) pcFail(k_pc_err_persist);
    const got = pcReadCache(mount, &s_read_blob);
    if (got != @as(u32, @intCast(n))) pcFail(k_pc_err_persist);
    if (!std.mem.eql(u8, s_live_blob[0..n], s_read_blob[0..n])) pcFail(k_pc_err_readback);

    if (!pcEngineInit(k_pc_font_px, font_len)) pcFail(k_pc_err_layout);
    if (reflow_cache_load(&s_engine, s_pc_body.ptr, s_pc_body.len, &s_read_blob, n) != k_ra8_ok) pcFail(k_pc_err_load);
    var n2: usize = 0;
    if (reflow_cache_serialize(&s_engine, s_pc_body.ptr, s_pc_body.len, &s_reser_blob, s_reser_blob.len, &n2) != k_ra8_ok) pcFail(k_pc_err_ser);
    const cache_crc = pcCrc32(s_reser_blob[0..n2]);
    writeVol(&g_pc_cache_crc, cache_crc);
    if (n2 != n or cache_crc != live_crc) pcFail(k_pc_err_crc);
    writeVol(&g_pc_crc_match, 1);

    if (!pcEngineInit(k_pc_font_px_alt, font_len)) pcFail(k_pc_err_layout);
    if (reflow_cache_load(&s_engine, s_pc_body.ptr, s_pc_body.len, &s_read_blob, n) != k_ra8_err_invalid_state) pcFail(k_pc_err_invalid);
    writeVol(&g_pc_invalidate, 1);

    pcPrint(s_msg_pass);
    pcPrint(if (readVol(&g_pc_hit) != 0) "1" else "0");
    pcPrint(s_msg_ok);

    while (true) {
        ra8_delay_ms(k_pc_frame_ms);
        writeVol(&g_pc_heartbeat, readVol(&g_pc_heartbeat) + 1);
    }
}
