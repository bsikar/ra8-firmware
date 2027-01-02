const std = @import("std");
const io = @import("ra8_io");
const fs = @import("fw_fs");
const core = @import("fw_core");
const board = @import("ra8_board");

const ok: u32 = 0;
const invalid_size: u32 = 0x105;
const checksum_mismatch: u32 = 0x502;
const null_ptr: u32 = 0x504;

const ra8_fs_mode_read: u8 = 0;
const ra8_fs_type_fat12 = fs.fs_type_fat12;
const ra8_io_block_size_bytes: usize = 512;

const demo_uart_baud: u32 = 115200;
const demo_disk_blocks: u32 = 512;
const demo_cache_slots: u32 = 32;
const demo_payload: usize = 128;
const demo_reads: u32 = 8;
const demo_seed_mul: u32 = 7;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8IoBlockdev = io.Blockdev;
const Ra8IoBlockdevRamState = io.BlockdevRamState;
const Ra8IoBlockdevCacheState = io.BlockdevCacheState;
const Ra8IoBlockdevCacheSlot = io.BlockdevCacheSlot;
const Ra8FsBackend = fs.Backend;
const Ra8IoStream = io.Stream;

const Ra8FsFormatOpts = fs.FormatOpts;

const ra8_log_init = core.log.init;
const ra8_log_emit_error_val = core.log.emitErrorVal;
const ra8_board_uart_console_flush = board.console.flush;
const ra8_io_blockdev_cache_stats = io.blockdev_cache.stats;
const ra8_io_vfs_mount = io.vfs.mount;
const ra8_fs_write_file = fs.writeFile;
const ra8_io_vfs_open = io.vfs.open;

const tag = "ra8_io_cache_demo";

var disk: [demo_disk_blocks * ra8_io_block_size_bytes]u8 = @splat(0);
var under_state = Ra8IoBlockdev{};
var ustate = Ra8IoBlockdevRamState{};
var cached = Ra8IoBlockdev{};
var cstate = Ra8IoBlockdevCacheState{};
var cache_data: [demo_cache_slots * ra8_io_block_size_bytes]u8 = @splat(0);
var cache_slots: [demo_cache_slots]Ra8IoBlockdevCacheSlot = @splat(Ra8IoBlockdevCacheSlot{});
var be_state = Ra8FsBackend{};
var uart = Ra8IoStream{};

fn checkErr(e: u32, msg: [:0]const u8) u32 {
    if (e != ok) ra8_log_emit_error_val(tag, msg.ptr, e);
    return e;
}

fn demoPrint(msg: [:0]const u8) void {
    _ = io.stream.puts(&uart, msg);
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = demo_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (board.bringup.run(@ptrCast(@alignCast(&cfg)), @ptrCast(@alignCast(&out))) != ok or board.console_stream.open(&uart) != ok) {
        while (true) {}
    }
}

fn demoMount(out_mnt: *?*fs.Mount) u32 {
    var e = checkErr(io.blockdev_ram.init(&under_state, &ustate, &disk, demo_disk_blocks, false), "blockdev init");
    if (e != ok) return e;
    e = checkErr(io.blockdev_cache.init(&cached, &cstate, &under_state, &cache_data, &cache_slots, demo_cache_slots), "cache init");
    if (e != ok) return e;
    e = checkErr(io.blockdev.asFsBackend(&cached, &be_state), "fs bridge");
    if (e != ok) return e;
    const opts = Ra8FsFormatOpts{ .type = ra8_fs_type_fat12, .label = "RAIO" };
    e = checkErr(fs.format(&be_state, &opts), "format");
    if (e != ok) return e;
    e = checkErr(fs.mount(&be_state, out_mnt), "mount");
    if (e != ok) return e;
    return checkErr(ra8_io_vfs_mount("ram", out_mnt.*), "vfs mount");
}

fn readOnce(expect: [*]const u8) u32 {
    var f: ?*anyopaque = null;
    const e = checkErr(ra8_io_vfs_open("ram:/HELLO.TXT", ra8_fs_mode_read, &f), "open");
    if (e != ok) return e;
    var got: [demo_payload]u8 = @splat(0);
    var got_len: u32 = 0;
    const read_err = checkErr(fs.read(@ptrCast(@alignCast(f.?)), got[0..demo_payload], &got_len), "read");
    const close_err = checkErr(fs.close(@ptrCast(@alignCast(f.?))), "close");
    if (read_err != ok) return read_err;
    if (close_err != ok) return close_err;
    if (got_len != demo_payload) return invalid_size;
    if (!std.mem.eql(u8, &got, expect[0..demo_payload])) return checksum_mismatch;
    return ok;
}

fn demoRun(out_hits: *u32, out_misses: *u32) u32 {
    var mnt: ?*fs.Mount = null;
    var e = checkErr(demoMount(&mnt), "mount stage");
    if (e != ok) return e;

    var data: [demo_payload]u8 = undefined;
    for (0..demo_payload) |i| {
        data[i] = @truncate(i * demo_seed_mul + 1);
    }
    e = checkErr(ra8_fs_write_file(mnt.?, "HELLO.TXT", data[0..demo_payload]), "write");
    if (e != ok) return e;

    var pass: u32 = 0;
    while (pass < demo_reads) : (pass += 1) {
        e = checkErr(readOnce(&data), "reread");
        if (e != ok) return e;
    }

    e = checkErr(ra8_io_blockdev_cache_stats(&cstate, out_hits, out_misses), "stats");
    if (e != ok) return e;
    if (out_hits.* == 0) return checksum_mismatch;
    return ok;
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = io.log.attach(&uart);
    demoPrint("ra8_io_cache_demo: boot\r\n");

    var hits: u32 = 0;
    var misses: u32 = 0;
    if (demoRun(&hits, &misses) == ok) {
        demoPrint("ra8_io_cache_demo: re-read x8 hits=");
        _ = io.stream.putU32(&uart, hits);
        demoPrint(" misses=");
        _ = io.stream.putU32(&uart, misses);
        demoPrint(" ram:/HELLO.TXT PASS\r\n");
    } else {
        demoPrint("ra8_io_cache_demo: FAIL\r\n");
    }
    _ = ra8_board_uart_console_flush();
    while (true) {}
}
