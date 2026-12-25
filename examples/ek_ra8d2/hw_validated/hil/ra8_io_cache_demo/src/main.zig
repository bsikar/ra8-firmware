const std = @import("std");
const io = @import("ra8_io");
const fs = @import("fw_fs");
const core = @import("fw_core");
const board = @import("ra8_board");

const k_ra8_ok: u32 = 0;
const k_ra8_err_invalid_size: u32 = 0x105;
const k_ra8_err_checksum_mismatch: u32 = 0x502;
const k_ra8_err_null_ptr: u32 = 0x504;

const k_ra8_fs_mode_read: u8 = 0;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_io_block_size_bytes: usize = 512;

const k_demo_uart_baud: u32 = 115200;
const k_demo_disk_blocks: u32 = 512;
const k_demo_cache_slots: u32 = 32;
const k_demo_payload: usize = 128;
const k_demo_reads: u32 = 8;
const k_demo_seed_mul: u32 = 7;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8IoBlockdev = extern struct {
    bytes: [8]u8 = @splat(0),
    _align: [0]u32 = .{},
};

const Ra8IoBlockdevRamState = extern struct {
    bytes: [12]u8 = @splat(0),
    _align: [0]u32 = .{},
};

const Ra8IoBlockdevCacheState = extern struct {
    bytes: [28]u8 = @splat(0),
    _align: [0]u32 = .{},
};

const Ra8IoBlockdevCacheSlot = extern struct {
    bytes: [12]u8 = @splat(0),
    _align: [0]u32 = .{},
};

const Ra8FsBackend = extern struct {
    bytes: [20]u8 = @splat(0),
    _align: [0]u32 = .{},
};

const Ra8IoStream = extern struct {
    bytes: [8]u8 = @splat(0),
    _align: [0]u32 = .{},
};

const Ra8FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

const ra8_log_init = core.log.init;
const ra8_log_emit_error_val = core.log.emitErrorVal;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u32 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_console_stream(out: *Ra8IoStream) u32 {
    return board.console_stream.open(@ptrCast(@alignCast(out)));
}
const ra8_board_uart_console_flush = board.console.flush;
inline fn ra8_io_log_attach(s: *Ra8IoStream) u32 {
    return io.abi.ra8_io_log_attach(@ptrCast(@alignCast(s)));
}
inline fn ra8_io_stream_puts(s: *Ra8IoStream, msg: [*:0]const u8) u32 {
    return io.abi.ra8_io_stream_puts(@ptrCast(@alignCast(s)), msg);
}
inline fn ra8_io_stream_put_u32(s: *Ra8IoStream, v: u32) u32 {
    return io.abi.ra8_io_stream_put_u32(@ptrCast(@alignCast(s)), v);
}
inline fn ra8_io_blockdev_ram_init(bd: *Ra8IoBlockdev, state: *Ra8IoBlockdevRamState, buf: [*]u8, blocks: u32, ro: bool) u32 {
    return io.abi.ra8_io_blockdev_ram_init(@ptrCast(@alignCast(bd)), @ptrCast(@alignCast(state)), buf, blocks, ro);
}
inline fn ra8_io_blockdev_cache_init(bd: *Ra8IoBlockdev, state: *Ra8IoBlockdevCacheState, under: *const Ra8IoBlockdev, data: [*]u8, slots: [*]Ra8IoBlockdevCacheSlot, n_slots: u32) u32 {
    return io.abi.ra8_io_blockdev_cache_init(@ptrCast(@alignCast(bd)), state, @ptrCast(@alignCast(under)), data, slots, n_slots);
}
const ra8_io_blockdev_cache_stats = io.abi.ra8_io_blockdev_cache_stats;
inline fn ra8_io_blockdev_as_fs_backend(bd: *const Ra8IoBlockdev, be: *Ra8FsBackend) u32 {
    return io.abi.ra8_io_blockdev_as_fs_backend(@ptrCast(@alignCast(bd)), be);
}
inline fn ra8_fs_format(be: *const Ra8FsBackend, opts: *const Ra8FsFormatOpts) u32 {
    return fs.abi.ra8_fs_format(@ptrCast(@alignCast(be)), @ptrCast(@alignCast(opts)));
}
inline fn ra8_fs_mount(be: *const Ra8FsBackend, out: *?*anyopaque) u32 {
    return fs.abi.ra8_fs_mount(@ptrCast(@alignCast(be)), @ptrCast(@alignCast(out)));
}
const ra8_io_vfs_mount = io.abi.ra8_io_vfs_mount;
const ra8_fs_write_file = fs.abi.ra8_fs_write_file;
const ra8_io_vfs_open = io.abi.ra8_io_vfs_open;
inline fn ra8_fs_read(f: ?*anyopaque, buf: [*]u8, bytes: u32, out_len: *u32) u32 {
    return fs.abi.ra8_fs_read(if (f) |p| @ptrCast(@alignCast(p)) else null, buf, bytes, out_len);
}
inline fn ra8_fs_close(f: ?*anyopaque) u32 {
    return fs.abi.ra8_fs_close(if (f) |p| @ptrCast(@alignCast(p)) else null);
}

const s_tag: [*:0]const u8 = "ra8_io_cache_demo";

var s_disk: [k_demo_disk_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_under = Ra8IoBlockdev{};
var s_ustate = Ra8IoBlockdevRamState{};
var s_cached = Ra8IoBlockdev{};
var s_cstate = Ra8IoBlockdevCacheState{};
var s_cache_data: [k_demo_cache_slots * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_cache_slots: [k_demo_cache_slots]Ra8IoBlockdevCacheSlot = @splat(Ra8IoBlockdevCacheSlot{});
var s_be = Ra8FsBackend{};
var s_uart = Ra8IoStream{};

fn checkErr(e: u32, msg: [*:0]const u8) u32 {
    if (e != k_ra8_ok) ra8_log_emit_error_val(s_tag, msg, e);
    return e;
}

fn demoPrint(msg: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, msg);
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_demo_uart_baud };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok or ra8_board_console_stream(&s_uart) != k_ra8_ok) {
        while (true) {}
    }
}

fn demoMount(out_mnt: *?*anyopaque) u32 {
    var e = checkErr(ra8_io_blockdev_ram_init(&s_under, &s_ustate, &s_disk, k_demo_disk_blocks, false), "blockdev init");
    if (e != k_ra8_ok) return e;
    e = checkErr(ra8_io_blockdev_cache_init(&s_cached, &s_cstate, &s_under, &s_cache_data, &s_cache_slots, k_demo_cache_slots), "cache init");
    if (e != k_ra8_ok) return e;
    e = checkErr(ra8_io_blockdev_as_fs_backend(&s_cached, &s_be), "fs bridge");
    if (e != k_ra8_ok) return e;
    const opts = Ra8FsFormatOpts{ .type = k_ra8_fs_type_fat12, .label = "RAIO" };
    e = checkErr(ra8_fs_format(&s_be, &opts), "format");
    if (e != k_ra8_ok) return e;
    e = checkErr(ra8_fs_mount(&s_be, out_mnt), "mount");
    if (e != k_ra8_ok) return e;
    return checkErr(ra8_io_vfs_mount("ram", out_mnt.*), "vfs mount");
}

fn readOnce(expect: [*]const u8) u32 {
    var f: ?*anyopaque = null;
    const e = checkErr(ra8_io_vfs_open("ram:/HELLO.TXT", k_ra8_fs_mode_read, &f), "open");
    if (e != k_ra8_ok) return e;
    var got: [k_demo_payload]u8 = @splat(0);
    var got_len: u32 = 0;
    const read_err = checkErr(ra8_fs_read(f, &got, k_demo_payload, &got_len), "read");
    const close_err = checkErr(ra8_fs_close(f), "close");
    if (read_err != k_ra8_ok) return read_err;
    if (close_err != k_ra8_ok) return close_err;
    if (got_len != k_demo_payload) return k_ra8_err_invalid_size;
    if (!std.mem.eql(u8, &got, expect[0..k_demo_payload])) return k_ra8_err_checksum_mismatch;
    return k_ra8_ok;
}

fn demoRun(out_hits: *u32, out_misses: *u32) u32 {
    var mnt: ?*anyopaque = null;
    var e = checkErr(demoMount(&mnt), "mount stage");
    if (e != k_ra8_ok) return e;

    var data: [k_demo_payload]u8 = undefined;
    for (0..k_demo_payload) |i| {
        data[i] = @truncate(i * k_demo_seed_mul + 1);
    }
    e = checkErr(ra8_fs_write_file(mnt, "HELLO.TXT", &data, k_demo_payload), "write");
    if (e != k_ra8_ok) return e;

    var pass: u32 = 0;
    while (pass < k_demo_reads) : (pass += 1) {
        e = checkErr(readOnce(&data), "reread");
        if (e != k_ra8_ok) return e;
    }

    e = checkErr(ra8_io_blockdev_cache_stats(&s_cstate, out_hits, out_misses), "stats");
    if (e != k_ra8_ok) return e;
    if (out_hits.* == 0) return k_ra8_err_checksum_mismatch;
    return k_ra8_ok;
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = ra8_io_log_attach(&s_uart);
    demoPrint("ra8_io_cache_demo: boot\r\n");

    var hits: u32 = 0;
    var misses: u32 = 0;
    if (demoRun(&hits, &misses) == k_ra8_ok) {
        demoPrint("ra8_io_cache_demo: re-read x8 hits=");
        _ = ra8_io_stream_put_u32(&s_uart, hits);
        demoPrint(" misses=");
        _ = ra8_io_stream_put_u32(&s_uart, misses);
        demoPrint(" ram:/HELLO.TXT PASS\r\n");
    } else {
        demoPrint("ra8_io_cache_demo: FAIL\r\n");
    }
    _ = ra8_board_uart_console_flush();
    while (true) {}
}
