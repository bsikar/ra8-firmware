//! RTOS + fw_fs wear-levelled FAT demo on OSPI for EK-RA8D2.

const rtos_rt = @import("rtos_runtime");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const wl_nor = @import("ra8_wear_level_nor");
const wear_fs = @import("ra8_wear_level_fs_backend");
const xspi_nor = @import("ra8_wear_level_xspi");
const fs = @import("fw_fs");

const ok: u16 = 0;
const ra8_fs_mode_read: u8 = 0;
const ra8_fs_type_fat12: u8 = 12;

const demo_baud: u32 = 115200;
const demo_thread_stack: usize = 8192;
const demo_file_chunk: usize = 64;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const FsBackend = fs.Backend;
const FsFormatOpts = fs.FormatOpts;
const FsLock = extern struct {
    acquire: ?*const fn (?*anyopaque) void = null,
    release: ?*const fn (?*anyopaque) void = null,
    ctx: ?*anyopaque,
};

comptime {
    if (@sizeOf(FsLock) != 12) @compileError("FsLock size mismatch");
}

const ra8_board_uart_console_flush = board.console.flush;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_fs_unmount = fs.abi.ra8_fs_unmount;
const ra8_fs_write_file = fs.abi.ra8_fs_write_file;

const test_msg = "Hello from wear-leveled FAT!";
const file_path: [:0]const u8 = "/wear_level_test.txt";

var nor_partition: wl_nor.NorPartition = .{};
var fs_backend: FsBackend = .{};
var fs_mount: ?*anyopaque = null;
var fs_mutex: rtos_rt.RtMutex = .{};
var demo_thread: rtos_rt.Thread = .{};
var demo_stack: [demo_thread_stack]u8 align(8) = undefined;
var thread_name = "fswl_demo".*;
var mutex_name = "fw_fs".*;

fn panicHalt() noreturn {
    _ = ra8_board_uart_console_flush();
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

fn norOpenOrPanic() void {
    xspi_nor.setBoardHooks(.{
        .io_expander_set_octospi_active = board.io_expander.setOctospiActive,
        .xspi_pins_init = board.pins.xspiInit,
    });
    nor_partition.format(&xspi_nor.init) catch {
        demoPrint("[fslx] nor_format failed\r\n");
        panicHalt();
    };
    nor_partition.open(&xspi_nor.init) catch {
        demoPrint("[fslx] nor_open failed\r\n");
        panicHalt();
    };
}

fn fsFormatOrPanic() void {
    if (wear_fs.bind(&nor_partition, &fs_backend) != ok) {
        demoPrint("[fslx] wear_fs_backend_bind failed\r\n");
        panicHalt();
    }
    const opts = FsFormatOpts{ .type = ra8_fs_type_fat12, .label = "FSWL" };
    if (fs.abi.ra8_fs_format(&fs_backend, &opts) != ok) {
        demoPrint("[fslx] ra8_fs_format failed\r\n");
        panicHalt();
    }
    if (fs.abi.ra8_fs_mount(&fs_backend, @ptrCast(@alignCast(&fs_mount))) != ok) {
        demoPrint("[fslx] ra8_fs_mount failed\r\n");
        panicHalt();
    }
}

fn writeTestFile() void {
    if (ra8_fs_write_file(fs_mount, file_path, test_msg.ptr, test_msg.len) != ok) {
        demoPrint("[fslx] ra8_fs_write_file failed\r\n");
        return;
    }
    demoPrint("[fslx] wrote /wear_level_test.txt: ");
    demoPrint(test_msg);
    demoPrint("\r\n");
}

fn readTestFile() void {
    var file: ?*anyopaque = null;
    if (fs.abi.ra8_fs_open(fs_mount, file_path.ptr, ra8_fs_mode_read, @ptrCast(@alignCast(&file))) != ok) {
        demoPrint("[fslx] ra8_fs_open(read) failed\r\n");
        return;
    }
    demoPrint("[fslx] readback: ");
    var buf: [demo_file_chunk]u8 = undefined;
    while (true) {
        var got: u32 = 0;
        if (fs.abi.ra8_fs_read(if (file) |p| @ptrCast(@alignCast(p)) else null, &buf, demo_file_chunk, &got) != ok) break;
        if (got == 0) break;
        const n: usize = @min(@as(usize, got), buf.len);
        _ = board.abi.ra8_board_uart_console_write(&buf, n);
    }
    demoPrint("\r\n");
    _ = fs.abi.ra8_fs_close(if (file) |p| @ptrCast(@alignCast(p)) else null);
}

fn threadEntry(thread_input: usize) void {
    _ = thread_input;
    demoPrint("[fslx] booting xSPI flash\r\n");
    demoPrint("[fslx] formatting + opening wear-level partition\r\n");
    norOpenOrPanic();
    demoPrint("[fslx] formatting + mounting FAT volume on wear-level partition\r\n");
    fsFormatOrPanic();
    writeTestFile();
    readTestFile();
    _ = ra8_fs_unmount(fs_mount);
    nor_partition.close() catch {};
    demoPrint("[fslx] done\r\n");
}

fn appDefine(first_unused_memory: ?*anyopaque) void {
    _ = first_unused_memory;
    fs_mutex.init(false) catch {};
    const lock = FsLock{ .acquire = &fsLockAcquire, .release = &fsLockRelease, .ctx = &fs_mutex };
    if (fs.abi.ra8_fs_set_lock(@ptrCast(&lock)) != ok) demoPrint("[fslx] ra8_fs_set_lock failed\r\n");
    demo_thread.spawn(.{ .name = "fslx_demo", .entry = &threadEntry, .stack = &demo_stack, .priority = 8 }) catch {};
}

pub fn main() void {
    const cfg = BringupCfg{ .console_baud = demo_baud };
    var out = BringupOut{};
    if (board.bringup.run(@ptrCast(@alignCast(&cfg)), @ptrCast(@alignCast(&out))) != ok) panicHalt();
    ra8_isr_globals_enable();
    demoPrint("[fslx] booting RTOS + fw_fs wear-levelling...\r\n");
    rtos_rt.setAppDefine(&appDefine);
    rtos_rt.enterKernel();
    panicHalt();
}
