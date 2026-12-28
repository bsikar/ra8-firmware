//! RTOS + fw_fs file-operations demo on the on-board OSPI flash.

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const wl_nor = @import("ra8_wear_level_nor");
const lx_fs = @import("ra8_lx_fs_backend");
const lx_xspi = @import("ra8_lx_xspi");
const fs = @import("fw_fs");

const k_ra8_ok: u16 = 0;
const k_ra8_err_not_found: u16 = 262;
const k_ra8_fs_mode_read: u8 = 0;
const k_ra8_fs_type_fat12: u8 = 12;

const TX_WAIT_FOREVER: u32 = 0xFFFFFFFF;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const TX_NO_INHERIT: u32 = 0;
const LX_SUCCESS: u32 = 0;

const k_demo_baud: u32 = 115200;
const k_demo_thread_stack: usize = 8192;
const k_demo_file_chunk: usize = 64;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const LxNorFlash = extern struct { raw: [122]u32 = @splat(0) };
const TxThread = extern struct { raw: [44]u32 = @splat(0) };
const TxMutex = extern struct { raw: [13]u32 = @splat(0) };
const FsBackend = extern struct { raw: [5]u32 = @splat(0) };
const FsFormatOpts = extern struct { type: u8 = 0, label: ?[*:0]const u8 = null, sectors_per_cluster: u8 = 0 };
const FsStat = extern struct { raw: [7]u64 = @splat(0) };
const FsLock = extern struct {
    acquire: *const fn (?*anyopaque) callconv(.c) void,
    release: *const fn (?*anyopaque) callconv(.c) void,
    ctx: ?*anyopaque,
};

comptime {
    if (@sizeOf(LxNorFlash) != 488) @compileError("LxNorFlash size mismatch");
    if (@sizeOf(TxThread) != 176) @compileError("TxThread size mismatch");
    if (@sizeOf(TxMutex) != 52) @compileError("TxMutex size mismatch");
    if (@sizeOf(FsBackend) != 20) @compileError("FsBackend size mismatch");
    if (@sizeOf(FsFormatOpts) != 12) @compileError("FsFormatOpts size mismatch");
    if (@sizeOf(FsStat) != 56) @compileError("FsStat size mismatch");
    if (@sizeOf(FsLock) != 12) @compileError("FsLock size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}
const ra8_isr_globals_enable = hal.isr.enableGlobals;
extern fn ra8_fs_set_lock(lock: *const FsLock) callconv(.c) u16;
inline fn ra8_fs_format(backend: *const FsBackend, opts: *const FsFormatOpts) u16 {
    return fs.abi.ra8_fs_format(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(opts)));
}
inline fn ra8_fs_mount(backend: *const FsBackend, out_handle: *?*anyopaque) u16 {
    return fs.abi.ra8_fs_mount(@ptrCast(@alignCast(backend)), @ptrCast(@alignCast(out_handle)));
}
const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
inline fn ra8_fs_open(handle: ?*anyopaque, path: [:0]const u8, mode: u8, out_file: *?*anyopaque) u16 {
    return fs.abi.ra8_fs_open(handle, path.ptr, mode, @ptrCast(@alignCast(out_file)));
}
inline fn ra8_fs_close(file: ?*anyopaque) u16 {
    return fs.abi.ra8_fs_close(if (file) |p| @ptrCast(@alignCast(p)) else null);
}
inline fn ra8_fs_read(file: ?*anyopaque, buf: [*]u8, max_len: u32, got_len: *u32) u16 {
    return fs.abi.ra8_fs_read(if (file) |p| @ptrCast(@alignCast(p)) else null, buf, max_len, got_len);
}
const ra8_fs_write_file = fs.abi.ra8_fs_write_file;
inline fn ra8_fs_listdir(handle: ?*anyopaque, path: [*:0]const u8, cb: *const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void, ctx: ?*anyopaque) u16 {
    return fs.abi.ra8_fs_listdir(handle, path, cb, ctx);
}
const ra8_fs_unlink = fs.abi.ra8_fs_unlink;
extern fn ra8_fs_stat(handle: ?*anyopaque, path: [*:0]const u8, out: *FsStat) callconv(.c) u16;
inline fn lx_fs_backend_bind(nor_flash: *LxNorFlash, out: *FsBackend) u16 {
    return lx_fs.lx_fs_backend_bind(@ptrCast(nor_flash), @ptrCast(out));
}
fn lx_nor_driver_ra8_xspi_initialize(nor_flash: *LxNorFlash) callconv(.c) u32 {
    return lx_xspi.lx_nor_driver_ra8_xspi_initialize(@ptrCast(nor_flash));
}
inline fn fw_wl_nor_initialize() u32 {
    return wl_nor.fw_wl_nor_initialize();
}
inline fn fw_wl_nor_format(nor_flash: *LxNorFlash, name: [*:0]u8, init_fn: *const fn (*LxNorFlash) callconv(.c) u32, info: ?*anyopaque) u32 {
    return wl_nor.fw_wl_nor_format(@ptrCast(nor_flash), name, @ptrCast(init_fn), info);
}
inline fn fw_wl_nor_open(nor_flash: *LxNorFlash, name: [*:0]u8, init_fn: *const fn (*LxNorFlash) callconv(.c) u32) u32 {
    return wl_nor.fw_wl_nor_open(@ptrCast(nor_flash), name, @ptrCast(init_fn));
}
inline fn fw_wl_nor_close(nor_flash: *LxNorFlash) u32 {
    return wl_nor.fw_wl_nor_close(@ptrCast(nor_flash));
}
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _txe_mutex_create(mutex_ptr: *TxMutex, name_ptr: [*:0]u8, inherit: u32, cb_size: u32) callconv(.c) u32;
extern fn _txe_mutex_get(mutex_ptr: *TxMutex, wait_option: u32) callconv(.c) u32;
extern fn _txe_mutex_put(mutex_ptr: *TxMutex) callconv(.c) u32;
extern fn _txe_thread_create(t: *TxThread, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, i: u32, s: ?*anyopaque, l: u32, p: u32, r: u32, c: u32, a: u32, sz: u32) callconv(.c) u32;

const s_readme_text = "fw_fs FAT on OSPI flash via LevelX.\r\n";
const s_readme_path: [:0]const u8 = "/readme.txt";
const s_scratch_path: [:0]const u8 = "/scratch.txt";

var s_nor_flash: LxNorFlash = .{};
var s_demo_thread: TxThread = .{};
var s_demo_stack: [k_demo_thread_stack]u8 align(8) = undefined;
var s_fs_mutex: TxMutex = .{};
var s_lx_flash_name = "ra8_xspi_nor".*;
var s_mutex_name = "fw_fs".*;
var s_thread_name = "fs_demo".*;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn demoPrint(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn fsLockAcquire(ctx: ?*anyopaque) callconv(.c) void {
    const raw = ctx orelse return;
    const m: *TxMutex = @ptrCast(@alignCast(raw));
    _ = _txe_mutex_get(m, TX_WAIT_FOREVER);
}

fn fsLockRelease(ctx: ?*anyopaque) callconv(.c) void {
    const raw = ctx orelse return;
    const m: *TxMutex = @ptrCast(@alignCast(raw));
    _ = _txe_mutex_put(m);
}

fn lxOpen() bool {
    if (fw_wl_nor_format(&s_nor_flash, &s_lx_flash_name, &lx_nor_driver_ra8_xspi_initialize, null) != LX_SUCCESS) {
        demoPrint("[fs] lx_nor_flash_format failed\r\n");
        return false;
    }
    if (fw_wl_nor_open(&s_nor_flash, &s_lx_flash_name, &lx_nor_driver_ra8_xspi_initialize) != LX_SUCCESS) {
        demoPrint("[fs] lx_nor_flash_open failed\r\n");
        return false;
    }
    return true;
}

fn fsFormatMount(out_backend: *FsBackend, out_mount: *?*anyopaque) bool {
    if (lx_fs_backend_bind(&s_nor_flash, out_backend) != k_ra8_ok) {
        demoPrint("[fs] lx_fs_backend_bind failed\r\n");
        return false;
    }
    const opts = FsFormatOpts{ .type = k_ra8_fs_type_fat12, .label = "RA8FS" };
    if (ra8_fs_format(out_backend, &opts) != k_ra8_ok) {
        demoPrint("[fs] ra8_fs_format failed\r\n");
        return false;
    }
    if (ra8_fs_mount(out_backend, out_mount) != k_ra8_ok) {
        demoPrint("[fs] ra8_fs_mount failed\r\n");
        return false;
    }
    return true;
}

fn readVerify(mount: ?*anyopaque, path: [:0]const u8, expected: []const u8) bool {
    var file: ?*anyopaque = null;
    if (ra8_fs_open(mount, path, k_ra8_fs_mode_read, &file) != k_ra8_ok) {
        demoPrint("[fs] ra8_fs_open(read) failed\r\n");
        return false;
    }
    var buf: [k_demo_file_chunk]u8 = undefined;
    var off: usize = 0;
    var ok = true;
    while (true) {
        var got: u32 = 0;
        if (ra8_fs_read(file, &buf, k_demo_file_chunk, &got) != k_ra8_ok) {
            ok = false;
            break;
        }
        if (got == 0) break;
        const got_len: usize = @intCast(got);
        if (got_len > buf.len or got_len > expected.len - off) {
            ok = false;
            break;
        }
        if (!std.mem.eql(u8, buf[0..got_len], expected[off .. off + got_len])) ok = false;
        off += got_len;
    }
    _ = ra8_fs_close(file);
    return ok and off == expected.len;
}

fn listEntry(name: [*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    _ = ctx;
    demoPrint("  ");
    demoPrint(std.mem.sliceTo(name, 0));
    demoPrint("\r\n");
}

fn fileOps(mount: ?*anyopaque) void {
    if (ra8_fs_write_file(mount, s_readme_path.ptr, s_readme_text.ptr, s_readme_text.len) != k_ra8_ok) {
        demoPrint("[fs] ra8_fs_write_file failed\r\n");
        return;
    }
    if (ra8_fs_write_file(mount, s_scratch_path.ptr, s_readme_text.ptr, s_readme_text.len) != k_ra8_ok) {
        demoPrint("[fs] ra8_fs_write_file failed\r\n");
        return;
    }
    demoPrint("[fs] root listing:\r\n");
    if (ra8_fs_listdir(mount, "/", &listEntry, null) != k_ra8_ok) {
        demoPrint("[fs] ra8_fs_listdir failed\r\n");
        return;
    }
    if (!readVerify(mount, s_readme_path, s_readme_text)) {
        demoPrint("[fs] readback mismatch\r\n");
        return;
    }
    demoPrint("[fs] readback verified\r\n");
    if (ra8_fs_unlink(mount, s_scratch_path.ptr) != k_ra8_ok) {
        demoPrint("[fs] ra8_fs_unlink failed\r\n");
        return;
    }
    var st = FsStat{};
    if (ra8_fs_stat(mount, s_scratch_path.ptr, &st) != k_ra8_err_not_found) {
        demoPrint("[fs] delete did not remove the file\r\n");
        return;
    }
    demoPrint("[fs] ospi FAT roundtrip ok\r\n");
}

fn threadEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    demoPrint("[fs] formatting + opening LevelX on OSPI flash\r\n");
    if (!lxOpen()) return;
    demoPrint("[fs] formatting + mounting FAT volume\r\n");
    var backend = FsBackend{};
    var mount: ?*anyopaque = null;
    if (!fsFormatMount(&backend, &mount)) {
        _ = fw_wl_nor_close(&s_nor_flash);
        return;
    }
    fileOps(mount);
    _ = ra8_fs_unmount(mount);
    _ = fw_wl_nor_close(&s_nor_flash);
    demoPrint("[fs] done\r\n");
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    _ = fw_wl_nor_initialize();
    _ = _txe_mutex_create(&s_fs_mutex, &s_mutex_name, TX_NO_INHERIT, @sizeOf(TxMutex));
    const lock = FsLock{ .acquire = &fsLockAcquire, .release = &fsLockRelease, .ctx = &s_fs_mutex };
    if (ra8_fs_set_lock(&lock) != k_ra8_ok) demoPrint("[fs] ra8_fs_set_lock failed\r\n");
    _ = _txe_thread_create(&s_demo_thread, &s_thread_name, &threadEntry, 0, @ptrCast(&s_demo_stack), s_demo_stack.len, 8, 8, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread));
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = k_demo_baud };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    demoPrint("[fs] booting RTOS + fw_fs on OSPI flash...\r\n");
    _tx_initialize_kernel_enter();
    panicHalt();
}
