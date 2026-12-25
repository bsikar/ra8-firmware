//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Transparent compress-on-write / decompress-on-read over the VFS.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const fs = @import("fw_fs");
const if_api = @import("fw_if_api");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;
const k_ra8_err_invalid_size: ra8_err_t = core.err.invalid_size;
const k_ra8_err_checksum_mismatch: ra8_err_t = 0x502;
const k_ra8_fs_type_fat12: u8 = fs.fs_type_fat12;
const k_ra8_io_block_size_bytes: usize = io.block_bytes;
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

var s_disk: [@as(usize, k_demo_disk_blocks) * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_bd_ram: io.Blockdev = .{ .iface = null, .ctx = null };
var s_bstate_ram: io.BlockdevRamState = .{};
var s_bd_dr: io.Blockdev = .{ .iface = null, .ctx = null };
var s_bstate_dr: io.BlockdevRamState = .{};
var s_be_ram: fs.Backend = .{};
var s_be_dr: fs.Backend = .{};
var s_uart: io.Stream = .{ .iface = null, .ctx = null };
var s_ust: io.StreamUartState = .{};
var s_payload: [k_demo_payload]u8 = @splat(0);
var s_blob: [k_demo_blob_cap]u8 = @splat(0);
var s_restored: [k_demo_payload]u8 = @splat(0);
var s_scratch: [k_ra8_compress_scratch_bytes]u8 = @splat(0);

fn demoPrint(msg: [*:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(&s_uart, msg);
}

fn setupOrHalt() void {
    var pclka_hz: u32 = 0;
    const bringup_cfg: board.bringup.Cfg = .{};
    var bringup_out: board.bringup.Rates = .{};
    const uart_mod: if_api.clock.Module = .{
        .kind = k_fw_clock_module_uart,
        .index = k_ra8_board_clock_uart_console,
    };
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok or
        if_api.clock.rateFor(@ptrCast(board.clock.handle()), uart_mod, &pclka_hz) != k_ra8_ok or
        hal.abi.ra8_pfs_route_peripheral(s_demo_txd, k_ra8_psel_sci_async, "demo.txd") != k_ra8_ok or
        hal.abi.ra8_pfs_route_peripheral(s_demo_rxd, k_ra8_psel_sci_async, "demo.rxd") != k_ra8_ok)
    {
        while (true) {}
    }
    const sci_cfg: hal.sci.Cfg = .{
        .baud = k_demo_uart_baud,
        .data_bits = k_ra8_sci_data_8,
        .parity = k_ra8_sci_parity_none,
        .stop_bits = k_ra8_sci_stop_1,
        .pclk_hz = pclka_hz,
    };
    if (hal.abi.ra8_sci_init(k_demo_uart_chan, &sci_cfg) != k_ra8_ok) {
        while (true) {}
    }
}

fn demoMount(bd: *io.Blockdev, be: *fs.Backend, name: [*:0]const u8) ra8_err_t {
    var err = io.blockdev.asFsBackend(bd, be);
    if (err != k_ra8_ok) return err;
    const opts: fs.FormatOpts = .{ .type = k_ra8_fs_type_fat12, .label = "RAIO" };
    err = fs.format(be, &opts);
    if (err != k_ra8_ok) return err;
    var mnt: ?*fs.Mount = null;
    err = fs.mount(be, &mnt);
    if (err != k_ra8_ok) return err;
    const mount = mnt orelse return core.err.null_ptr;
    return io.vfs.mount(name, mount);
}

fn demoRoundtrip(prefix: []const u8, out_blob_len: *u32) ra8_err_t {
    var path: [32]u8 = @splat(0);
    const suffix = "STORY.RBK";
    if (prefix.len >= path.len or suffix.len >= path.len - prefix.len) return k_ra8_err_invalid_size;
    @memcpy(path[0..prefix.len], prefix);
    @memcpy(path[prefix.len..][0..suffix.len], suffix);
    path[prefix.len + suffix.len] = 0;

    var blob_len: u32 = 0;
    var err = io.compress.write(@ptrCast(&path), &s_payload, &s_scratch, &s_blob, &blob_len);
    if (err != k_ra8_ok) return err;

    var out_len: u32 = 0;
    err = io.compress.read(@ptrCast(&path), &s_blob, &s_restored, &out_len);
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
    var err = io.blockdev.ramInit(&s_bd_ram, &s_bstate_ram, &s_disk, k_demo_disk_blocks, false);
    if (err != k_ra8_ok) return err;
    err = demoMount(&s_bd_ram, &s_be_ram, "ram");
    if (err != k_ra8_ok) return err;
    var ram_blob_len: u32 = 0;
    err = demoRoundtrip("ram:/", &ram_blob_len);
    if (err != k_ra8_ok) return err;

    err = io.abi.ra8_io_blockdev_sdram_init(&s_bd_dr, &s_bstate_dr, k_demo_disk_blocks);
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
    core.log.init();
    setupOrHalt();
    _ = io.stream.uartInit(&s_uart, &s_ust, k_demo_uart_chan);
    _ = io.abi.ra8_io_log_attach(&s_uart);
    demoPrint("compress_demo: boot\r\n");

    var blob_len: u32 = 0;
    if (demoRun(&blob_len) == k_ra8_ok) {
        demoPrint("compress_demo: ram+dr 4096 -> ");
        _ = io.abi.ra8_io_stream_put_u32(&s_uart, blob_len);
        demoPrint(" bytes -> 4096 round-trip PASS\r\n");
    } else {
        demoPrint("compress_demo: FAIL\r\n");
    }
    _ = hal.abi.ra8_sci_flush(k_demo_uart_chan);
    while (true) {}
}
