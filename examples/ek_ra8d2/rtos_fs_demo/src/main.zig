//! RTOS + fw_fs file-operations demo on the on-board OSPI flash.

const tx_rt = @import("ra8_c6proto").tx_types;
const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const wl_nor = @import("ra8_wear_level_nor");
const lx_fs = @import("ra8_lx_fs_backend");
const lx_xspi = @import("ra8_lx_xspi");
const fs = @import("fw_fs");

const ra8_ok: u16 = 0;
const not_found: u16 = 262;
const ra8_fs_mode_read: u8 = 0;
const ra8_fs_type_fat12: u8 = 12;

const TX_WAIT_FOREVER: u32 = 0xFFFFFFFF;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;
const TX_NO_INHERIT: u32 = 0;
const LX_SUCCESS: u32 = 0;

const demo_baud: u32 = 115200;
const demo_thread_stack: usize = 8192;
const demo_file_chunk: usize = 64;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const LxNorFlash = extern struct { raw: [122]u32 = @splat(0) };
const TxThread = extern struct { raw: [44]u32 = @splat(0) };
const TxMutex = extern struct { raw: [13]u32 = @splat(0) };
const FsBackend = extern struct { raw: [5]u32 = @splat(0) };
const FsFormatOpts = extern struct { type: u8 = 0, label: ?[*:0]const u8 = null, sectors_per_cluster: u8 = 0 };
const FsStat = extern struct { raw: [7]u64 = @splat(0) };
const FsLock = extern struct {
    acquire: ?*const fn (?*anyopaque) void = null,
    release: ?*const fn (?*anyopaque) void = null,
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

const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
const ra8_fs_write_file = fs.abi.ra8_fs_write_file;
const ra8_fs_unlink = fs.abi.ra8_fs_unlink;
inline fn lx_fs_backend_bind(nor_flash: *LxNorFlash, out: *FsBackend) u16 {
    return lx_fs.lx_fs_backend_bind(@ptrCast(nor_flash), @ptrCast(out));
}
fn lx_nor_driver_ra8_xspi_initialize(nor_flash: *LxNorFlash) u32 {
    lx_xspi.setBoardHooks(.{
        .io_expander_set_octospi_active = board.io_expander.setOctospiActive,
        .xspi_pins_init = board.pins.xspiInit,
    });
    return lx_xspi.lx_nor_driver_ra8_xspi_initialize(@ptrCast(nor_flash));
}
inline fn fw_wl_nor_initialize() u32 {
    return wl_nor.fw_wl_nor_initialize();
}
inline fn fw_wl_nor_format(nor_flash: *LxNorFlash, name: [*:0]u8, init_fn: *const fn (*LxNorFlash) u32, info: ?*anyopaque) u32 {
    return wl_nor.fw_wl_nor_format(@ptrCast(nor_flash), name, @ptrCast(&init_fn), info);
}
inline fn fw_wl_nor_open(nor_flash: *LxNorFlash, name: [*:0]u8, init_fn: *const fn (*LxNorFlash) u32) u32 {
    return wl_nor.fw_wl_nor_open(@ptrCast(nor_flash), name, @ptrCast(init_fn));
}
inline fn fw_wl_nor_close(nor_flash: *LxNorFlash) u32 {
    return wl_nor.fw_wl_nor_close(@ptrCast(nor_flash));
}

const readme_text = "fw_fs FAT on OSPI flash via LevelX.\r\n";
const readme_path: [:0]const u8 = "/readme.txt";
const scratch_path: [:0]const u8 = "/scratch.txt";

var nor_flash_val: LxNorFlash = .{};
var demo_thread: TxThread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = undefined;
var fs_mutex: TxMutex = .{};
var lx_flash_name = "ra8_xspi_nor".*;
var mutex_name = "fw_fs".*;
var thread_name = "fs_demo".*;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn demoPrint(s: []const u8) void {
    _ = board.abi.ra8_board_uart_console_write(s.ptr, s.len);
}

fn fsLockAcquire(ctx: ?*anyopaque) void {
    const raw = ctx orelse return;
    const m: *TxMutex = @ptrCast(@alignCast(raw));
    _ = tx_rt._tx_mutex_get(@ptrCast(@alignCast(m)), TX_WAIT_FOREVER);
}

fn fsLockRelease(ctx: ?*anyopaque) void {
    const raw = ctx orelse return;
    const m: *TxMutex = @ptrCast(@alignCast(raw));
    _ = tx_rt._tx_mutex_put(@ptrCast(@alignCast(m)));
}

fn lxOpen() bool {
    if (fw_wl_nor_format(&nor_flash_val, &lx_flash_name, &lx_nor_driver_ra8_xspi_initialize, null) != LX_SUCCESS) {
        demoPrint("[fs] lx_nor_flash_format failed\r\n");
        return false;
    }
    if (fw_wl_nor_open(&nor_flash_val, &lx_flash_name, &lx_nor_driver_ra8_xspi_initialize) != LX_SUCCESS) {
        demoPrint("[fs] lx_nor_flash_open failed\r\n");
        return false;
    }
    return true;
}

fn fsFormatMount(out_backend: *FsBackend, out_mount: *?*anyopaque) bool {
    if (lx_fs_backend_bind(&nor_flash_val, out_backend) != ra8_ok) {
        demoPrint("[fs] lx_fs_backend_bind failed\r\n");
        return false;
    }
    const opts = FsFormatOpts{ .type = ra8_fs_type_fat12, .label = "RA8FS" };
    if (fs.abi.ra8_fs_format(@ptrCast(@alignCast(out_backend)), @ptrCast(@alignCast(&opts))) != ra8_ok) {
        demoPrint("[fs] ra8_fs_format failed\r\n");
        return false;
    }
    if (fs.abi.ra8_fs_mount(@ptrCast(@alignCast(out_backend)), @ptrCast(@alignCast(out_mount))) != ra8_ok) {
        demoPrint("[fs] ra8_fs_mount failed\r\n");
        return false;
    }
    return true;
}

fn readVerify(mount: ?*anyopaque, path: [:0]const u8, expected: []const u8) bool {
    var file: ?*anyopaque = null;
    if (fs.abi.ra8_fs_open(mount, path.ptr, ra8_fs_mode_read, @ptrCast(@alignCast(&file))) != ra8_ok) {
        demoPrint("[fs] ra8_fs_open(read) failed\r\n");
        return false;
    }
    var buf: [demo_file_chunk]u8 = undefined;
    var off: usize = 0;
    var ok = true;
    while (true) {
        var got: u32 = 0;
        if (fs.abi.ra8_fs_read(if (file) |p| @ptrCast(@alignCast(p)) else null, &buf, demo_file_chunk, &got) != ra8_ok) {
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
    _ = fs.abi.ra8_fs_close(if (file) |p| @ptrCast(@alignCast(p)) else null);
    return ok and off == expected.len;
}

fn listEntry(name: [*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
    _ = attr;
    _ = size;
    _ = ctx;
    demoPrint("  ");
    demoPrint(std.mem.sliceTo(name, 0));
    demoPrint("\r\n");
}

fn fileOps(mount: ?*anyopaque) void {
    if (ra8_fs_write_file(mount, readme_path.ptr, readme_text.ptr, readme_text.len) != ra8_ok) {
        demoPrint("[fs] ra8_fs_write_file failed\r\n");
        return;
    }
    if (ra8_fs_write_file(mount, scratch_path.ptr, readme_text.ptr, readme_text.len) != ra8_ok) {
        demoPrint("[fs] ra8_fs_write_file failed\r\n");
        return;
    }
    demoPrint("[fs] root listing:\r\n");
    if (fs.abi.ra8_fs_listdir(mount, "/", &listEntry, null) != ra8_ok) {
        demoPrint("[fs] ra8_fs_listdir failed\r\n");
        return;
    }
    if (!readVerify(mount, readme_path, readme_text)) {
        demoPrint("[fs] readback mismatch\r\n");
        return;
    }
    demoPrint("[fs] readback verified\r\n");
    if (ra8_fs_unlink(mount, scratch_path.ptr) != ra8_ok) {
        demoPrint("[fs] ra8_fs_unlink failed\r\n");
        return;
    }
    var st = FsStat{};
    if (fs.abi.ra8_fs_stat(mount, scratch_path.ptr, @ptrCast(&st)) != not_found) {
        demoPrint("[fs] delete did not remove the file\r\n");
        return;
    }
    demoPrint("[fs] ospi FAT roundtrip ok\r\n");
}

fn threadEntry(thread_input: u32) void {
    _ = thread_input;
    demoPrint("[fs] formatting + opening LevelX on OSPI flash\r\n");
    if (!lxOpen()) return;
    demoPrint("[fs] formatting + mounting FAT volume\r\n");
    var backend = FsBackend{};
    var mount: ?*anyopaque = null;
    if (!fsFormatMount(&backend, &mount)) {
        _ = fw_wl_nor_close(&nor_flash_val);
        return;
    }
    fileOps(mount);
    _ = ra8_fs_unmount(mount);
    _ = fw_wl_nor_close(&nor_flash_val);
    demoPrint("[fs] done\r\n");
}

fn txApplicationDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    _ = fw_wl_nor_initialize();
    _ = tx_rt._txe_mutex_create(@ptrCast(@alignCast(&fs_mutex)), &mutex_name, TX_NO_INHERIT, @sizeOf(TxMutex));
    const lock = FsLock{ .acquire = &fsLockAcquire, .release = &fsLockRelease, .ctx = &fs_mutex };
    if (fs.abi.ra8_fs_set_lock(@ptrCast(&lock)) != ra8_ok) demoPrint("[fs] ra8_fs_set_lock failed\r\n");
    _ = tx_rt._txe_thread_create(@ptrCast(@alignCast(&demo_thread)), &thread_name, @ptrCast(&threadEntry), 0, @ptrCast(&demo_stack), demo_stack.len, 8, 8, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread));
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = demo_baud };
    var out = BringupOut{};
    if (board.bringup.run(@ptrCast(@alignCast(&cfg)), @ptrCast(@alignCast(&out))) != ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    demoPrint("[fs] booting RTOS + fw_fs on OSPI flash...\r\n");
    tx_rt.setAppDefine(&txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
    panicHalt();
}
