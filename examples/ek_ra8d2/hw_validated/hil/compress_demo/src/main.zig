//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Transparent compress-on-write / decompress-on-read over the VFS.

const std = @import("std");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_size: ra8_err_t = 0x105;
const k_ra8_err_checksum_mismatch: ra8_err_t = 0x502;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_io_block_size_bytes: usize = 512;
const k_ra8_compress_scratch_bytes: u32 = 319296;
const k_ra8_port_13: u16 = 13;
const k_ra8_pin_2: u16 = 2;
const k_ra8_pin_3: u16 = 3;
const k_ra8_psel_sci_async: u8 = 0x04;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_console: u8 = 3;

const k_demo_uart_chan: u8 = 8;
const k_demo_uart_baud: u32 = 115200;
const k_demo_disk_blocks: u32 = 512;
const k_demo_payload: u32 = 4096;
const k_demo_blob_cap: u32 = 8192;
const k_demo_pin_shift: u4 = 8;
const k_demo_seed_mul: u32 = 31;
const k_demo_pattern_mod: u32 = 7;

const s_demo_txd: u16 = (k_ra8_port_13 << k_demo_pin_shift) | k_ra8_pin_2;
const s_demo_rxd: u16 = (k_ra8_port_13 << k_demo_pin_shift) | k_ra8_pin_3;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const fw_clock_module_t = extern struct { kind: u8, index: u8 };
const ra8_sci_cfg_t = extern struct {
    baud: u32,
    data_bits: u8,
    parity: u8,
    stop_bits: u8,
    pclk_hz: u32,
};
const ra8_fs_format_opts_t = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};
const ra8_io_blockdev_t = extern struct { raw: [8]u8 align(4) = @splat(0) };
const ra8_io_blockdev_ram_state_t = extern struct { raw: [12]u8 align(4) = @splat(0) };
const ra8_fs_backend_t = extern struct { raw: [20]u8 align(4) = @splat(0) };
const ra8_io_stream_t = extern struct { raw: [8]u8 align(4) = @splat(0) };
const ra8_io_stream_uart_state_t = extern struct { raw: [1]u8 = @splat(0) };
const ra8_fs_mount_t = opaque {};

comptime {
    if (@sizeOf(ra8_sci_cfg_t) != 12) @compileError("ra8_sci_cfg_t");
    if (@sizeOf(ra8_io_blockdev_t) != 8) @compileError("blockdev");
    if (@sizeOf(ra8_io_blockdev_ram_state_t) != 12) @compileError("ram_state");
    if (@sizeOf(ra8_fs_backend_t) != 20) @compileError("fs_backend");
    if (@sizeOf(ra8_io_stream_t) != 8) @compileError("stream");
    if (@sizeOf(ra8_io_stream_uart_state_t) != 1) @compileError("uart_state");
}

extern fn ra8_log_init() callconv(.c) void;
inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_board_clock() callconv(.c) *const anyopaque;
extern fn fw_clock_rate_for(clk: *const anyopaque, module: fw_clock_module_t, out_hz: *u32) callconv(.c) ra8_err_t;
extern fn ra8_pfs_route_peripheral(pin: u16, func: u8, tag: [*:0]const u8) callconv(.c) ra8_err_t;
extern fn ra8_sci_init(channel: u8, cfg: *const ra8_sci_cfg_t) callconv(.c) ra8_err_t;
extern fn ra8_sci_flush(channel: u8) callconv(.c) ra8_err_t;
extern fn ra8_io_stream_uart_init(s: *ra8_io_stream_t, st: *ra8_io_stream_uart_state_t, chan: u8) callconv(.c) ra8_err_t;
extern fn ra8_io_log_attach(s: *ra8_io_stream_t) callconv(.c) ra8_err_t;
extern fn ra8_io_stream_puts(s: *ra8_io_stream_t, msg: [*:0]const u8) callconv(.c) ra8_err_t;
extern fn ra8_io_stream_put_u32(s: *ra8_io_stream_t, val: u32) callconv(.c) ra8_err_t;
extern fn ra8_io_blockdev_ram_init(bd: *ra8_io_blockdev_t, st: *ra8_io_blockdev_ram_state_t, mem: [*]u8, blocks: u32, read_only: bool) callconv(.c) ra8_err_t;
extern fn ra8_io_blockdev_sdram_init(bd: *ra8_io_blockdev_t, st: *ra8_io_blockdev_ram_state_t, blocks: u32) callconv(.c) ra8_err_t;
extern fn ra8_io_blockdev_as_fs_backend(bd: *const ra8_io_blockdev_t, out_be: *ra8_fs_backend_t) callconv(.c) ra8_err_t;
extern fn ra8_fs_format(be: *const ra8_fs_backend_t, opts: *const ra8_fs_format_opts_t) callconv(.c) ra8_err_t;
extern fn ra8_fs_mount(be: *const ra8_fs_backend_t, out_mnt: *?*ra8_fs_mount_t) callconv(.c) ra8_err_t;
extern fn ra8_io_vfs_mount(name: [*:0]const u8, mnt: *ra8_fs_mount_t) callconv(.c) ra8_err_t;
extern fn ra8_vfs_compress_write(path: [*:0]const u8, src: [*]const u8, src_len: u32, scratch: [*]u8, scratch_len: u32, blob: [*]u8, blob_cap: u32, out_blob_len: *u32) callconv(.c) ra8_err_t;
extern fn ra8_vfs_compress_read(path: [*:0]const u8, blob: [*]u8, blob_cap: u32, dst: [*]u8, dst_cap: u32, out_len: *u32) callconv(.c) ra8_err_t;

var s_disk: [@as(usize, k_demo_disk_blocks) * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_bd_ram: ra8_io_blockdev_t = .{};
var s_bstate_ram: ra8_io_blockdev_ram_state_t = .{};
var s_bd_dr: ra8_io_blockdev_t = .{};
var s_bstate_dr: ra8_io_blockdev_ram_state_t = .{};
var s_be_ram: ra8_fs_backend_t = .{};
var s_be_dr: ra8_fs_backend_t = .{};
var s_uart: ra8_io_stream_t = .{};
var s_ust: ra8_io_stream_uart_state_t = .{};
var s_payload: [k_demo_payload]u8 = @splat(0);
var s_blob: [k_demo_blob_cap]u8 = @splat(0);
var s_restored: [k_demo_payload]u8 = @splat(0);
var s_scratch: [k_ra8_compress_scratch_bytes]u8 = @splat(0);

fn demoPrint(msg: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, msg);
}

fn setupOrHalt() void {
    var pclka_hz: u32 = 0;
    const bringup_cfg: ra8_board_bringup_cfg_t = .{};
    var bringup_out: ra8_board_bringup_out_t = .{};
    const uart_mod: fw_clock_module_t = .{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_console,
    };
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok or
        fw_clock_rate_for(ra8_board_clock(), uart_mod, &pclka_hz) != k_ra8_ok or
        ra8_pfs_route_peripheral(s_demo_txd, k_ra8_psel_sci_async, "demo.txd") != k_ra8_ok or
        ra8_pfs_route_peripheral(s_demo_rxd, k_ra8_psel_sci_async, "demo.rxd") != k_ra8_ok)
    {
        while (true) {}
    }
    const sci_cfg: ra8_sci_cfg_t = .{
        .baud = k_demo_uart_baud,
        .data_bits = k_ra8_sci_data_8,
        .parity = k_ra8_sci_parity_none,
        .stop_bits = k_ra8_sci_stop_1,
        .pclk_hz = pclka_hz,
    };
    if (ra8_sci_init(k_demo_uart_chan, &sci_cfg) != k_ra8_ok) {
        while (true) {}
    }
}

fn demoMount(bd: *ra8_io_blockdev_t, be: *ra8_fs_backend_t, name: [*:0]const u8) ra8_err_t {
    var err = ra8_io_blockdev_as_fs_backend(bd, be);
    if (err != k_ra8_ok) return err;
    const opts: ra8_fs_format_opts_t = .{ .type = k_ra8_fs_type_fat12, .label = "RAIO" };
    err = ra8_fs_format(be, &opts);
    if (err != k_ra8_ok) return err;
    var mnt: ?*ra8_fs_mount_t = null;
    err = ra8_fs_mount(be, &mnt);
    if (err != k_ra8_ok) return err;
    return ra8_io_vfs_mount(name, mnt.?);
}

fn demoRoundtrip(prefix: []const u8, out_blob_len: *u32) ra8_err_t {
    var path: [32]u8 = @splat(0);
    const suffix = "STORY.RBK";
    if (prefix.len + suffix.len + 1 > path.len) return k_ra8_err_invalid_size;
    @memcpy(path[0..prefix.len], prefix);
    @memcpy(path[prefix.len..][0..suffix.len], suffix);
    path[prefix.len + suffix.len] = 0;

    var blob_len: u32 = 0;
    var err = ra8_vfs_compress_write(@ptrCast(&path), &s_payload, k_demo_payload, &s_scratch, k_ra8_compress_scratch_bytes, &s_blob, k_demo_blob_cap, &blob_len);
    if (err != k_ra8_ok) return err;

    var out_len: u32 = 0;
    err = ra8_vfs_compress_read(@ptrCast(&path), &s_blob, k_demo_blob_cap, &s_restored, k_demo_payload, &out_len);
    if (err != k_ra8_ok) return err;
    if (out_len != k_demo_payload) return k_ra8_err_invalid_size;
    if (!std.mem.eql(u8, &s_restored, &s_payload)) return k_ra8_err_checksum_mismatch;
    out_blob_len.* = blob_len;
    return k_ra8_ok;
}

fn demoRun(out_blob_len: *u32) ra8_err_t {
    var i: u32 = 0;
    while (i < k_demo_payload) : (i += 1) {
        s_payload[i] = @intCast((i * k_demo_seed_mul) % k_demo_pattern_mod);
    }
    var err = ra8_io_blockdev_ram_init(&s_bd_ram, &s_bstate_ram, &s_disk, k_demo_disk_blocks, false);
    if (err != k_ra8_ok) return err;
    err = demoMount(&s_bd_ram, &s_be_ram, "ram");
    if (err != k_ra8_ok) return err;
    var ram_blob_len: u32 = 0;
    err = demoRoundtrip("ram:/", &ram_blob_len);
    if (err != k_ra8_ok) return err;

    err = ra8_io_blockdev_sdram_init(&s_bd_dr, &s_bstate_dr, k_demo_disk_blocks);
    if (err != k_ra8_ok) return err;
    err = demoMount(&s_bd_dr, &s_be_dr, "dr");
    if (err != k_ra8_ok) return err;
    var dr_blob_len: u32 = 0;
    err = demoRoundtrip("dr:/", &dr_blob_len);
    if (err != k_ra8_ok) return err;

    out_blob_len.* = ram_blob_len;
    return k_ra8_ok;
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = ra8_io_stream_uart_init(&s_uart, &s_ust, k_demo_uart_chan);
    _ = ra8_io_log_attach(&s_uart);
    demoPrint("compress_demo: boot\r\n");

    var blob_len: u32 = 0;
    if (demoRun(&blob_len) == k_ra8_ok) {
        demoPrint("compress_demo: ram+dr 4096 -> ");
        _ = ra8_io_stream_put_u32(&s_uart, blob_len);
        demoPrint(" bytes -> 4096 round-trip PASS\r\n");
    } else {
        demoPrint("compress_demo: FAIL\r\n");
    }
    _ = ra8_sci_flush(k_demo_uart_chan);
    while (true) {}
}
