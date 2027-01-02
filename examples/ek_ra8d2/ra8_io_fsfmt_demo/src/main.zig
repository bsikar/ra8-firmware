const std = @import("std");
const if_api = @import("fw_if_api");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const fs = @import("fw_fs");
const core = @import("fw_core");
const board = @import("ra8_board");

const ok: u32 = 0;
const invalid_size: u32 = 0x105;
const not_found: u32 = 0x106;
const not_supported: u32 = 0x107;
const busy: u32 = 265;
const invalid_state: u32 = 0x104;
const null_ptr: u32 = 0x504;

const ra8_fs_mode_read: u8 = 0;
const ra8_fs_type_fat12 = fs.fs_type_fat12;
const ra8_fs_attr_read_only: u8 = 0x01;
const ra8_fs_attr_directory: u8 = 0x10;
const ra8_io_block_size_bytes: usize = 512;
const ra8_io_fsfmt_fat_max_name_utf8: u16 = 741;

const ra8_psel_sci_async: u8 = 4;
const ra8_sci_data_8: u8 = 8;
const ra8_sci_parity_none: u8 = 0;
const ra8_sci_stop_1: u8 = 0;
const fw_clock_module_uart: u8 = 2;
const ra8_board_clock_uart_console: u8 = 3;

const demo_uart_chan: u8 = 8;
const demo_uart_baud: u32 = 115200;
const demo_disk_blocks: u32 = 512;
const demo_stub_blocks: u32 = 8;
const demo_stub_maxname: u16 = 16;
const demo_stub_magic: u8 = 0x5A;
const demo_txd: u16 = (13 << 8) | 2;
const demo_rxd: u16 = (13 << 8) | 3;

const FwClockModule = extern struct { kind: u8, index: u8 };
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8SciCfg = extern struct { baud: u32, data_bits: u8, parity: u8, stop_bits: u8, pclk_hz: u32 };
const Ra8IoBlockdev = io.Blockdev;
const Ra8IoBlockdevRamState = io.BlockdevRamState;
const Ra8IoStream = io.Stream;
const Ra8IoStreamUartState = io.StreamUartState;
const Ra8FsFormatOpts = fs.FormatOpts;

const Ra8FsStat = fs.Stat;

const Ra8FsBackend = fs.Backend;

const Ra8IoFsfmtCaps = io.FsfmtCaps;

const Ra8IoFsfmtOps = io.FsfmtOps;

const Ra8IoFsfmt = io.Fsfmt;

const ra8_log_init = core.log.init;
const ra8_log_emit_error_val = core.log.emitErrorVal;
const ra8_board_clock = board.clock.handle;
inline fn fw_clock_rate_for(clk: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) u32 {
    return if_api.clock.rateFor(@ptrCast(@alignCast(clk)), .{ .kind = mod.kind, .index = mod.index }, out_hz);
}
const ra8_pfs_route_peripheral = hal.gpio.pfsRoutePeripheral;
const ra8_sci_flush = hal.sci.flush;
const ra8_io_fsfmt_init = io.fsfmt.init;
const ra8_io_fsfmt_register = io.fsfmt.register;

const tag = "ra8_io_fsfmt_demo";
const demo_stub_payload = "registered-format-data";

const DemoStubMount = struct { mounted: bool = false };
const DemoStubFile = struct { offset: u32 = 0, open: bool = false };

var disk: [demo_disk_blocks * ra8_io_block_size_bytes]u8 = @splat(0);
var stub_disk: [demo_stub_blocks * ra8_io_block_size_bytes]u8 = @splat(0);
var bd_state = Ra8IoBlockdev{};
var bstate = Ra8IoBlockdevRamState{};
var be_state = Ra8FsBackend{};
var uart = Ra8IoStream{};
var ust = Ra8IoStreamUartState{};
var demo_stub_mount = DemoStubMount{};
var demo_stub_file = DemoStubFile{};

fn checkErr(e: u32, msg: [:0]const u8) u32 {
    if (e != ok) ra8_log_emit_error_val(tag, msg.ptr, e);
    return e;
}

fn demoPrint(msg: []const u8) void {
    _ = io.stream.puts(&uart, msg);
}

fn stubProbe(be_raw: ?*const anyopaque) bool {
    const be_opt: ?*const Ra8FsBackend = @ptrCast(@alignCast(be_raw));
    const be = be_opt orelse return false;
    const read_fn = be.read_block orelse return false;
    var blk: [ra8_io_block_size_bytes]u8 = undefined;
    if (read_fn(be.ctx, 0, 1, &blk) != ok) return false;
    return blk[0] == demo_stub_magic;
}

fn stubMount(be_raw: ?*const anyopaque, out_mount: ?*?*anyopaque) u16 {
    const om = out_mount orelse return @intCast(null_ptr);
    if (!stubProbe(be_raw)) return @intCast(not_found);
    if (demo_stub_mount.mounted) return @intCast(busy);
    demo_stub_mount.mounted = true;
    om.* = &demo_stub_mount;
    return @intCast(ok);
}

fn stubUnmount(mount_ctx: ?*anyopaque) u16 {
    if (mount_ctx != @as(?*anyopaque, &demo_stub_mount) or !demo_stub_mount.mounted or demo_stub_file.open) {
        return @intCast(invalid_state);
    }
    demo_stub_mount.mounted = false;
    return @intCast(ok);
}

fn stubOpen(mount_ctx: ?*anyopaque, path_opt: ?[]const u8, mode: u8, out_file: ?*?*anyopaque) u16 {
    const of = out_file orelse return @intCast(null_ptr);
    const path = path_opt orelse return @intCast(null_ptr);
    if (mount_ctx != @as(?*anyopaque, &demo_stub_mount) or !demo_stub_mount.mounted) return @intCast(invalid_state);
    if (mode != ra8_fs_mode_read) return @intCast(not_supported);
    if (!std.mem.eql(u8, path, "/README.TXT")) return @intCast(not_found);
    if (demo_stub_file.open) return @intCast(busy);
    demo_stub_file.offset = 0;
    demo_stub_file.open = true;
    of.* = &demo_stub_file;
    return @intCast(ok);
}

fn stubClose(file_ctx: ?*anyopaque) u16 {
    if (file_ctx != @as(?*anyopaque, &demo_stub_file) or !demo_stub_file.open) return @intCast(invalid_state);
    demo_stub_file.open = false;
    return @intCast(ok);
}

fn stubRead(file_ctx: ?*anyopaque, buf_raw: ?*anyopaque, bytes: u32, out_read: ?*u32) u16 {
    const buf_opt: ?[*]u8 = @ptrCast(buf_raw);
    const or_p = out_read orelse return @intCast(null_ptr);
    if (buf_opt == null and bytes != 0) return @intCast(null_ptr);
    if (file_ctx != @as(?*anyopaque, &demo_stub_file) or !demo_stub_file.open) return @intCast(invalid_state);
    const size: u32 = demo_stub_payload.len;
    const count: u32 = @min(bytes, size - demo_stub_file.offset);
    if (count > 0) {
        const dst = buf_opt orelse return @intCast(null_ptr);
        @memcpy(dst[0..count], demo_stub_payload[demo_stub_file.offset..][0..count]);
    }
    demo_stub_file.offset += count;
    or_p.* = count;
    return @intCast(ok);
}

fn stubSeek(file_ctx: ?*anyopaque, offset_bytes: u64) u16 {
    if (file_ctx != @as(?*anyopaque, &demo_stub_file) or !demo_stub_file.open) return @intCast(invalid_state);
    const size: u32 = demo_stub_payload.len;
    demo_stub_file.offset = if (offset_bytes > size) size else @intCast(offset_bytes);
    return @intCast(ok);
}

fn stubTell(file_ctx: ?*const anyopaque, out_offset: ?*u64) u16 {
    const oo = out_offset orelse return @intCast(null_ptr);
    if (file_ctx != @as(?*const anyopaque, &demo_stub_file) or !demo_stub_file.open) return @intCast(invalid_state);
    oo.* = demo_stub_file.offset;
    return @intCast(ok);
}

fn stubSize(file_ctx: ?*const anyopaque, out_bytes: ?*u64) u16 {
    const ob = out_bytes orelse return @intCast(null_ptr);
    if (file_ctx != @as(?*const anyopaque, &demo_stub_file) or !demo_stub_file.open) return @intCast(invalid_state);
    ob.* = demo_stub_payload.len;
    return @intCast(ok);
}

fn stubStat(mount_ctx: ?*anyopaque, path: []const u8, out: *Ra8FsStat) u16 {
    if (mount_ctx != @as(?*anyopaque, &demo_stub_mount) or !demo_stub_mount.mounted) return @intCast(invalid_state);
    out.* = .{};
    if (std.mem.eql(u8, path, "/")) {
        out.attr = ra8_fs_attr_directory;
        out.is_directory = true;
        return @intCast(ok);
    }
    if (std.mem.eql(u8, path, "/README.TXT")) {
        out.attr = ra8_fs_attr_read_only;
        out.size_bytes = demo_stub_payload.len;
        return @intCast(ok);
    }
    return @intCast(not_found);
}

fn stubListdir(mount_ctx: ?*anyopaque, path: []const u8, cb: io.ListdirCb, cb_ctx: ?*anyopaque) u16 {
    if (mount_ctx != @as(?*anyopaque, &demo_stub_mount) or !demo_stub_mount.mounted) return @intCast(invalid_state);
    if (!std.mem.eql(u8, path, "/")) return @intCast(not_found);
    cb("README.TXT", ra8_fs_attr_read_only, demo_stub_payload.len, cb_ctx);
    return @intCast(ok);
}

const demo_stub_ops = Ra8IoFsfmtOps{
    .probe = stubProbe,
    .mount = stubMount,
    .unmount = stubUnmount,
    .open = stubOpen,
    .close = stubClose,
    .read = stubRead,
    .seek = stubSeek,
    .tell = stubTell,
    .size = stubSize,
    .stat = stubStat,
    .listdir = stubListdir,
};

const demo_stub = Ra8IoFsfmt{
    .name = "stub",
    .caps = .{
        .max_name_len = demo_stub_maxname,
        .read_only = true,
        .supports_mkdir = false,
        .supports_streaming_write = false,
        .case_sensitive = true,
    },
    .ops = &demo_stub_ops,
};

fn setupOrHalt() void {
    var pclka_hz: u32 = 0;
    const bcfg = Ra8BoardBringupCfg{};
    var bout = Ra8BoardBringupOut{};
    const cmod = FwClockModule{ .kind = fw_clock_module_uart, .index = ra8_board_clock_uart_console };
    if (board.bringup.run(@ptrCast(@alignCast(&bcfg)), @ptrCast(@alignCast(&bout))) != ok or
        fw_clock_rate_for(ra8_board_clock(), cmod, &pclka_hz) != ok or
        ra8_pfs_route_peripheral(demo_txd, ra8_psel_sci_async, "demo.txd") != ok or
        ra8_pfs_route_peripheral(demo_rxd, ra8_psel_sci_async, "demo.rxd") != ok)
    {
        while (true) {}
    }
    const scfg = Ra8SciCfg{
        .baud = demo_uart_baud,
        .data_bits = ra8_sci_data_8,
        .parity = ra8_sci_parity_none,
        .stop_bits = ra8_sci_stop_1,
        .pclk_hz = pclka_hz,
    };
    if (hal.sci.init(demo_uart_chan, @ptrCast(@alignCast(&scfg))) != ok) {
        while (true) {}
    }
}

fn probeFat(out_fmt: *?*const Ra8IoFsfmt) u32 {
    var e = checkErr(io.blockdev_ram.init(&bd_state, &bstate, &disk, demo_disk_blocks, false), "blockdev init");
    if (e != ok) return e;
    e = checkErr(io.blockdev.asFsBackend(&bd_state, &be_state), "fs bridge");
    if (e != ok) return e;
    const opts = Ra8FsFormatOpts{ .type = ra8_fs_type_fat12, .label = "RAIO" };
    e = checkErr(fs.format(&be_state, &opts), "format");
    if (e != ok) return e;
    e = checkErr(ra8_io_fsfmt_init(), "fsfmt init");
    if (e != ok) return e;
    e = checkErr(io.fsfmt.probe(&be_state, @ptrCast(out_fmt)), "probe fat");
    if (e != ok) return e;
    const fmt = out_fmt.* orelse return not_found;
    if (!std.mem.eql(u8, fmt.name orelse return not_found, "fat")) return not_found;
    if (fmt.caps.read_only or !fmt.caps.supports_streaming_write) return not_supported;
    if (fmt.caps.max_name_len != ra8_io_fsfmt_fat_max_name_utf8) return invalid_size;
    return ok;
}

fn probeForeign() u32 {
    var e = checkErr(ra8_io_fsfmt_register(&demo_stub), "register stub");
    if (e != ok) return e;
    var bd = Ra8IoBlockdev{};
    var state = Ra8IoBlockdevRamState{};
    e = checkErr(io.blockdev_ram.init(&bd, &state, &stub_disk, demo_stub_blocks, false), "stub blockdev");
    if (e != ok) return e;
    var blk: [ra8_io_block_size_bytes]u8 = @splat(0);
    blk[0] = demo_stub_magic;
    e = checkErr(io.blockdev.write(&bd, 0, 1, &blk), "stub mark");
    if (e != ok) return e;
    var be = Ra8FsBackend{};
    e = checkErr(io.blockdev.asFsBackend(&bd, &be), "stub bridge");
    if (e != ok) return e;
    var fmt_opt: ?*const Ra8IoFsfmt = null;
    e = checkErr(io.fsfmt.probe(&be, @ptrCast(&fmt_opt)), "probe stub");
    if (e != ok) return e;
    const fmt = fmt_opt orelse return not_found;
    if (!std.mem.eql(u8, fmt.name orelse return not_found, "stub")) return not_found;
    if (!fmt.caps.read_only or !fmt.caps.case_sensitive) return not_supported;
    return ok;
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = io.stream_uart.init(&uart, &ust, demo_uart_chan);
    _ = io.log.attach(&uart);
    demoPrint("ra8_io_fsfmt_demo: boot\r\n");

    var fat_opt: ?*const Ra8IoFsfmt = null;
    if (probeFat(&fat_opt) == ok and probeForeign() == ok and fat_opt != null) {
        const fat = fat_opt orelse {
            demoPrint("ra8_io_fsfmt_demo: FAIL\r\n");
            _ = ra8_sci_flush(demo_uart_chan);
            while (true) {}
        };
        demoPrint("ra8_io_fsfmt_demo: probed ");
        demoPrint(fat.name orelse "");
        demoPrint(" maxname=");
        _ = io.stream.putU32(&uart, fat.caps.max_name_len);
        demoPrint(" + foreign stub seam PASS\r\n");
    } else {
        demoPrint("ra8_io_fsfmt_demo: FAIL\r\n");
    }
    _ = ra8_sci_flush(demo_uart_chan);
    while (true) {}
}
