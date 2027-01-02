//! RTOS + fw_fs file-operations demo on the on-board OSPI flash.

const rtos_rt = @import("rtos_runtime");
const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const wl_nor = @import("ra8_wear_level_nor");
const wear_fs = @import("ra8_wear_level_fs_backend");
const xspi_nor = @import("ra8_wear_level_xspi");
const fs = @import("fw_fs");

const ra8_ok: u16 = 0;
const not_found: u16 = 262;
const ra8_fs_mode_read: u8 = 0;
const ra8_fs_type_fat12: u8 = 12;

const demo_baud: u32 = 115200;
const demo_thread_stack: usize = 8192;
const demo_file_chunk: usize = 64;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const FsBackend = fs.Backend;
const FsFormatOpts = fs.FormatOpts;
const FsStat = fs.Stat;
const FsLock = extern struct {
    acquire: ?*const fn (?*anyopaque) void = null,
    release: ?*const fn (?*anyopaque) void = null,
    ctx: ?*anyopaque,
};

comptime {
    if (@sizeOf(FsLock) != 12) @compileError("FsLock size mismatch");
}

const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
const ra8_fs_write_file = fs.abi.ra8_fs_write_file;
const ra8_fs_unlink = fs.abi.ra8_fs_unlink;

const readme_text = "fw_fs FAT on OSPI flash via ra8_wear_level.\r\n";
const readme_path: [:0]const u8 = "/readme.txt";
const scratch_path: [:0]const u8 = "/scratch.txt";

var nor_partition: wl_nor.NorPartition = .{};
var demo_thread: rtos_rt.Thread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = undefined;
var fs_mutex: rtos_rt.RtMutex = .{};

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn demoPrint(s: []const u8) void {
    _ = board.abi.ra8_board_uart_console_write(s.ptr, s.len);
}

fn fsLockAcquire(ctx: ?*anyopaque) void {
    const raw = ctx orelse return;
    const m: *rtos_rt.RtMutex = @ptrCast(@alignCast(raw));
    m.lock(rtos_rt.wait_forever) catch {};
}

fn fsLockRelease(ctx: ?*anyopaque) void {
    const raw = ctx orelse return;
    const m: *rtos_rt.RtMutex = @ptrCast(@alignCast(raw));
    m.unlock() catch {};
}

fn norOpen() bool {
    xspi_nor.setBoardHooks(.{
        .io_expander_set_octospi_active = board.io_expander.setOctospiActive,
        .xspi_pins_init = board.pins.xspiInit,
    });
    nor_partition.format(&xspi_nor.init) catch {
        demoPrint("[fs] nor_format failed\r\n");
        return false;
    };
    nor_partition.open(&xspi_nor.init) catch {
        demoPrint("[fs] nor_open failed\r\n");
        return false;
    };
    return true;
}

fn fsFormatMount(out_backend: *FsBackend, out_mount: *?*anyopaque) bool {
    if (wear_fs.bind(&nor_partition, out_backend) != ra8_ok) {
        demoPrint("[fs] wear_fs_backend bind failed\r\n");
        return false;
    }
    const opts = FsFormatOpts{ .type = ra8_fs_type_fat12, .label = "RA8FS" };
    if (fs.abi.ra8_fs_format(out_backend, &opts) != ra8_ok) {
        demoPrint("[fs] ra8_fs_format failed\r\n");
        return false;
    }
    if (fs.abi.ra8_fs_mount(out_backend, @ptrCast(@alignCast(out_mount))) != ra8_ok) {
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
    if (fs.abi.ra8_fs_stat(mount, scratch_path.ptr, &st) != not_found) {
        demoPrint("[fs] delete did not remove the file\r\n");
        return;
    }
    demoPrint("[fs] ospi FAT roundtrip ok\r\n");
}

fn threadEntry(thread_input: usize) void {
    _ = thread_input;
    demoPrint("[fs] formatting + opening wear-level partition on OSPI flash\r\n");
    if (!norOpen()) return;
    demoPrint("[fs] formatting + mounting FAT volume\r\n");
    var backend = FsBackend{};
    var mount: ?*anyopaque = null;
    if (!fsFormatMount(&backend, &mount)) {
        nor_partition.close() catch {};
        return;
    }
    fileOps(mount);
    _ = ra8_fs_unmount(mount);
    nor_partition.close() catch {};
    demoPrint("[fs] done\r\n");
}

fn appDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    fs_mutex.init(false) catch {};
    const lock = FsLock{ .acquire = &fsLockAcquire, .release = &fsLockRelease, .ctx = &fs_mutex };
    if (fs.abi.ra8_fs_set_lock(@ptrCast(&lock)) != ra8_ok) demoPrint("[fs] ra8_fs_set_lock failed\r\n");
    demo_thread.spawn(.{ .name = "fs_demo", .entry = &threadEntry, .stack = &demo_stack, .priority = 8 }) catch {};
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = demo_baud };
    var out = BringupOut{};
    if (board.bringup.run(@ptrCast(@alignCast(&cfg)), @ptrCast(@alignCast(&out))) != ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    demoPrint("[fs] booting RTOS + fw_fs on OSPI flash...\r\n");
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
    panicHalt();
}
