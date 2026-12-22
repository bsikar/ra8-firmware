const std = @import("std");

const k_ra8_ok: u32 = 0;
const k_ra8_err_invalid_size: u32 = 0x105;
const k_ra8_err_not_found: u32 = 0x106;
const k_ra8_err_not_supported: u32 = 0x107;
const k_ra8_err_busy: u32 = 265;
const k_ra8_err_invalid_state: u32 = 0x104;
const k_ra8_err_null_ptr: u32 = 0x504;

const k_ra8_fs_mode_read: u8 = 0;
const k_ra8_fs_type_fat12: u8 = 12;
const k_ra8_fs_attr_read_only: u8 = 0x01;
const k_ra8_fs_attr_directory: u8 = 0x10;
const k_ra8_io_block_size_bytes: usize = 512;
const k_ra8_io_fsfmt_fat_max_name_utf8: u16 = 741;

const k_ra8_psel_sci_async: u8 = 4;
const k_ra8_sci_data_8: u8 = 8;
const k_ra8_sci_parity_none: u8 = 0;
const k_ra8_sci_stop_1: u8 = 0;
const k_fw_clock_module_uart: u8 = 2;
const k_ra8_board_clock_uart_console: u8 = 3;

const k_demo_uart_chan: u8 = 8;
const k_demo_uart_baud: u32 = 115200;
const k_demo_disk_blocks: u32 = 512;
const k_demo_stub_blocks: u32 = 8;
const k_demo_stub_maxname: u16 = 16;
const k_demo_stub_magic: u8 = 0x5A;
const s_demo_txd: u16 = (13 << 8) | 2;
const s_demo_rxd: u16 = (13 << 8) | 3;

const FwClockModule = extern struct { kind: u8, index: u8 };
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8SciCfg = extern struct { baud: u32, data_bits: u8, parity: u8, stop_bits: u8, pclk_hz: u32 };
const Ra8IoBlockdev = extern struct { bytes: [8]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoBlockdevRamState = extern struct { bytes: [12]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoStream = extern struct { bytes: [8]u8 = @splat(0), _align: [0]u32 = .{} };
const Ra8IoStreamUartState = extern struct { bytes: [1]u8 = @splat(0) };
const Ra8FsFormatOpts = extern struct { type: u8 = 0, label: ?[*:0]const u8 = null, sectors_per_cluster: u8 = 0 };

const Ra8FsStat = extern struct {
    bytes: [56]u8 = @splat(0),
    _align: [0]u64 = .{},
};

const Ra8FsBackend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, [*]u8) callconv(.c) u16 = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, [*]const u8) callconv(.c) u16 = null,
    get_capacity: ?*const fn (?*anyopaque, *u64, *u32) callconv(.c) u16 = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

const Ra8IoFsfmtCaps = extern struct {
    directory_workspace_bytes: u32 = 0,
    max_name_len: u16 = 0,
    max_open_directories: u16 = 0,
    directory_workspace_align: u8 = 0,
    read_only: bool = false,
    supports_mkdir: bool = false,
    supports_rmdir: bool = false,
    supports_streaming_write: bool = false,
    supports_timestamps: bool = false,
    supports_free_space: bool = false,
    supports_dir_cursor: bool = false,
    supports_sync: bool = false,
    atomic_rename: bool = false,
    durable_sync: bool = false,
    unicode_names: bool = false,
    case_sensitive: bool = false,
};

const Ra8IoFsfmtOps = extern struct {
    probe: ?*const fn (?*const Ra8FsBackend) callconv(.c) bool = null,
    mount: ?*const fn (?*const Ra8FsBackend, *?*anyopaque) callconv(.c) u16 = null,
    unmount: ?*const fn (?*anyopaque) callconv(.c) u16 = null,
    open: ?*const fn (?*anyopaque, ?[*:0]const u8, u8, *?*anyopaque) callconv(.c) u16 = null,
    close: ?*const fn (?*anyopaque) callconv(.c) u16 = null,
    read: ?*const fn (?*anyopaque, ?[*]u8, u32, *u32) callconv(.c) u16 = null,
    write: ?*const anyopaque = null,
    seek: ?*const fn (?*anyopaque, u64) callconv(.c) u16 = null,
    tell: ?*const fn (?*const anyopaque, *u64) callconv(.c) u16 = null,
    size: ?*const fn (?*const anyopaque, *u64) callconv(.c) u16 = null,
    sync: ?*const anyopaque = null,
    stat: ?*const fn (?*anyopaque, ?[*:0]const u8, ?*Ra8FsStat) callconv(.c) u16 = null,
    listdir: ?*const fn (?*anyopaque, ?[*:0]const u8, ?*const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) u16 = null,
    dir_open: ?*const anyopaque = null,
    dir_next: ?*const anyopaque = null,
    dir_close: ?*const anyopaque = null,
    unlink: ?*const anyopaque = null,
    rename: ?*const anyopaque = null,
    mkdir: ?*const anyopaque = null,
    rmdir: ?*const anyopaque = null,
    free_space: ?*const anyopaque = null,
};

const Ra8IoFsfmt = extern struct {
    name: [*:0]const u8,
    caps: Ra8IoFsfmtCaps,
    ops: *const Ra8IoFsfmtOps,
};

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_error_val(tag: [*:0]const u8, msg: [*:0]const u8, val: u32) callconv(.c) void;
extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
inline fn fw_clock_rate_for(clk: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) u32 {
    const Abi = struct {
        extern fn fw_clock_rate_for(clk: ?*const anyopaque, mod: FwClockModule, out_hz: *u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_clock_rate_for(clk, mod, out_hz));
}
inline fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) u32 {
    const Abi = struct {
        extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_pfs_route_peripheral(pin, psel, owner));
}
inline fn ra8_sci_init(chan: u8, cfg: *const Ra8SciCfg) u32 {
    const Abi = struct {
        extern fn ra8_sci_init(chan: u8, cfg: *const Ra8SciCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_init(chan, cfg));
}
inline fn ra8_sci_flush(chan: u8) u32 {
    const Abi = struct {
        extern fn ra8_sci_flush(chan: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sci_flush(chan));
}
inline fn ra8_io_stream_uart_init(s: *Ra8IoStream, st: *Ra8IoStreamUartState, chan: u8) u32 {
    const Abi = struct {
        extern fn ra8_io_stream_uart_init(s: *Ra8IoStream, st: *Ra8IoStreamUartState, chan: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_stream_uart_init(s, st, chan));
}
inline fn ra8_io_log_attach(s: *Ra8IoStream) u32 {
    const Abi = struct {
        extern fn ra8_io_log_attach(s: *Ra8IoStream) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_log_attach(s));
}
inline fn ra8_io_stream_puts(s: *Ra8IoStream, msg: [*:0]const u8) u32 {
    const Abi = struct {
        extern fn ra8_io_stream_puts(s: *Ra8IoStream, msg: [*:0]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_stream_puts(s, msg));
}
inline fn ra8_io_stream_put_u32(s: *Ra8IoStream, v: u32) u32 {
    const Abi = struct {
        extern fn ra8_io_stream_put_u32(s: *Ra8IoStream, v: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_stream_put_u32(s, v));
}
inline fn ra8_io_blockdev_ram_init(bd: *Ra8IoBlockdev, st: *Ra8IoBlockdevRamState, buf: [*]u8, blocks: u32, ro: bool) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_ram_init(bd: *Ra8IoBlockdev, st: *Ra8IoBlockdevRamState, buf: [*]u8, blocks: u32, ro: bool) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_ram_init(bd, st, buf, blocks, ro));
}
inline fn ra8_io_blockdev_write(bd: *const Ra8IoBlockdev, lba: u32, count: u32, buf: [*]const u8) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_write(bd: *const Ra8IoBlockdev, lba: u32, count: u32, buf: [*]const u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_write(bd, lba, count, buf));
}
inline fn ra8_io_blockdev_as_fs_backend(bd: *const Ra8IoBlockdev, be: *Ra8FsBackend) u32 {
    const Abi = struct {
        extern fn ra8_io_blockdev_as_fs_backend(bd: *const Ra8IoBlockdev, be: *Ra8FsBackend) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_blockdev_as_fs_backend(bd, be));
}
inline fn ra8_fs_format(be: *const Ra8FsBackend, opts: *const Ra8FsFormatOpts) u32 {
    const Abi = struct {
        extern fn ra8_fs_format(be: *const Ra8FsBackend, opts: *const Ra8FsFormatOpts) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_fs_format(be, opts));
}
inline fn ra8_io_fsfmt_init() u32 {
    const Abi = struct {
        extern fn ra8_io_fsfmt_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_fsfmt_init());
}
inline fn ra8_io_fsfmt_register(fmt: *const Ra8IoFsfmt) u32 {
    const Abi = struct {
        extern fn ra8_io_fsfmt_register(fmt: *const Ra8IoFsfmt) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_fsfmt_register(fmt));
}
inline fn ra8_io_fsfmt_probe(be: *const Ra8FsBackend, out: *?*const Ra8IoFsfmt) u32 {
    const Abi = struct {
        extern fn ra8_io_fsfmt_probe(be: *const Ra8FsBackend, out: *?*const Ra8IoFsfmt) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_io_fsfmt_probe(be, out));
}

const s_tag: [*:0]const u8 = "ra8_io_fsfmt_demo";
const s_demo_stub_payload = "registered-format-data";

const DemoStubMount = struct { mounted: bool = false };
const DemoStubFile = struct { offset: u32 = 0, open: bool = false };

var s_disk: [k_demo_disk_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_stub_disk: [k_demo_stub_blocks * k_ra8_io_block_size_bytes]u8 = @splat(0);
var s_bd = Ra8IoBlockdev{};
var s_bstate = Ra8IoBlockdevRamState{};
var s_be = Ra8FsBackend{};
var s_uart = Ra8IoStream{};
var s_ust = Ra8IoStreamUartState{};
var s_demo_stub_mount = DemoStubMount{};
var s_demo_stub_file = DemoStubFile{};

fn checkErr(e: u32, msg: [*:0]const u8) u32 {
    if (e != k_ra8_ok) ra8_log_emit_error_val(s_tag, msg, e);
    return e;
}

fn demoPrint(msg: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, msg);
}

fn stubProbe(be_opt: ?*const Ra8FsBackend) callconv(.c) bool {
    const be = be_opt orelse return false;
    const read_fn = be.read_block orelse return false;
    var blk: [k_ra8_io_block_size_bytes]u8 = undefined;
    if (read_fn(be.ctx, 0, 1, &blk) != k_ra8_ok) return false;
    return blk[0] == k_demo_stub_magic;
}

fn stubMount(be_opt: ?*const Ra8FsBackend, out_mount: *?*anyopaque) callconv(.c) u16 {
    if (!stubProbe(be_opt)) return @intCast(k_ra8_err_not_found);
    if (s_demo_stub_mount.mounted) return @intCast(k_ra8_err_busy);
    s_demo_stub_mount.mounted = true;
    out_mount.* = &s_demo_stub_mount;
    return @intCast(k_ra8_ok);
}

fn stubUnmount(mount_ctx: ?*anyopaque) callconv(.c) u16 {
    if (mount_ctx != @as(?*anyopaque, &s_demo_stub_mount) or !s_demo_stub_mount.mounted or s_demo_stub_file.open) {
        return @intCast(k_ra8_err_invalid_state);
    }
    s_demo_stub_mount.mounted = false;
    return @intCast(k_ra8_ok);
}

fn stubOpen(mount_ctx: ?*anyopaque, path_opt: ?[*:0]const u8, mode: u8, out_file: *?*anyopaque) callconv(.c) u16 {
    const path = path_opt orelse return @intCast(k_ra8_err_null_ptr);
    if (mount_ctx != @as(?*anyopaque, &s_demo_stub_mount) or !s_demo_stub_mount.mounted) return @intCast(k_ra8_err_invalid_state);
    if (mode != k_ra8_fs_mode_read) return @intCast(k_ra8_err_not_supported);
    if (!std.mem.eql(u8, std.mem.span(path), "/README.TXT")) return @intCast(k_ra8_err_not_found);
    if (s_demo_stub_file.open) return @intCast(k_ra8_err_busy);
    s_demo_stub_file.offset = 0;
    s_demo_stub_file.open = true;
    out_file.* = &s_demo_stub_file;
    return @intCast(k_ra8_ok);
}

fn stubClose(file_ctx: ?*anyopaque) callconv(.c) u16 {
    if (file_ctx != @as(?*anyopaque, &s_demo_stub_file) or !s_demo_stub_file.open) return @intCast(k_ra8_err_invalid_state);
    s_demo_stub_file.open = false;
    return @intCast(k_ra8_ok);
}

fn stubRead(file_ctx: ?*anyopaque, buf_opt: ?[*]u8, bytes: u32, out_read: *u32) callconv(.c) u16 {
    if (buf_opt == null and bytes != 0) return @intCast(k_ra8_err_null_ptr);
    if (file_ctx != @as(?*anyopaque, &s_demo_stub_file) or !s_demo_stub_file.open) return @intCast(k_ra8_err_invalid_state);
    const size: u32 = s_demo_stub_payload.len;
    const count: u32 = @min(bytes, size - s_demo_stub_file.offset);
    if (count > 0) {
        @memcpy(buf_opt.?[0..count], s_demo_stub_payload[s_demo_stub_file.offset..][0..count]);
    }
    s_demo_stub_file.offset += count;
    out_read.* = count;
    return @intCast(k_ra8_ok);
}

fn stubSeek(file_ctx: ?*anyopaque, offset_bytes: u64) callconv(.c) u16 {
    if (file_ctx != @as(?*anyopaque, &s_demo_stub_file) or !s_demo_stub_file.open) return @intCast(k_ra8_err_invalid_state);
    const size: u32 = s_demo_stub_payload.len;
    s_demo_stub_file.offset = if (offset_bytes > size) size else @intCast(offset_bytes);
    return @intCast(k_ra8_ok);
}

fn stubTell(file_ctx: ?*const anyopaque, out_offset: *u64) callconv(.c) u16 {
    if (file_ctx != @as(?*const anyopaque, &s_demo_stub_file) or !s_demo_stub_file.open) return @intCast(k_ra8_err_invalid_state);
    out_offset.* = s_demo_stub_file.offset;
    return @intCast(k_ra8_ok);
}

fn stubSize(file_ctx: ?*const anyopaque, out_bytes: *u64) callconv(.c) u16 {
    if (file_ctx != @as(?*const anyopaque, &s_demo_stub_file) or !s_demo_stub_file.open) return @intCast(k_ra8_err_invalid_state);
    out_bytes.* = s_demo_stub_payload.len;
    return @intCast(k_ra8_ok);
}

fn stubStat(mount_ctx: ?*anyopaque, path_opt: ?[*:0]const u8, out_opt: ?*Ra8FsStat) callconv(.c) u16 {
    const path = path_opt orelse return @intCast(k_ra8_err_null_ptr);
    const out = out_opt orelse return @intCast(k_ra8_err_null_ptr);
    if (mount_ctx != @as(?*anyopaque, &s_demo_stub_mount) or !s_demo_stub_mount.mounted) return @intCast(k_ra8_err_invalid_state);
    out.* = .{};
    const p = std.mem.span(path);
    if (std.mem.eql(u8, p, "/")) {
        out.bytes[48] = k_ra8_fs_attr_directory;
        out.bytes[49] = 1;
        return @intCast(k_ra8_ok);
    }
    if (std.mem.eql(u8, p, "/README.TXT")) {
        out.bytes[48] = k_ra8_fs_attr_read_only;
        const sz: u64 = s_demo_stub_payload.len;
        @memcpy(out.bytes[0..8], std.mem.asBytes(&sz));
        return @intCast(k_ra8_ok);
    }
    return @intCast(k_ra8_err_not_found);
}

fn stubListdir(mount_ctx: ?*anyopaque, path_opt: ?[*:0]const u8, cb_opt: ?*const fn ([*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void, cb_ctx: ?*anyopaque) callconv(.c) u16 {
    const path = path_opt orelse return @intCast(k_ra8_err_null_ptr);
    const cb = cb_opt orelse return @intCast(k_ra8_err_null_ptr);
    if (mount_ctx != @as(?*anyopaque, &s_demo_stub_mount) or !s_demo_stub_mount.mounted) return @intCast(k_ra8_err_invalid_state);
    if (!std.mem.eql(u8, std.mem.span(path), "/")) return @intCast(k_ra8_err_not_found);
    cb("README.TXT", k_ra8_fs_attr_read_only, s_demo_stub_payload.len, cb_ctx);
    return @intCast(k_ra8_ok);
}

const s_demo_stub_ops = Ra8IoFsfmtOps{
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

const s_demo_stub = Ra8IoFsfmt{
    .name = "stub",
    .caps = .{
        .max_name_len = k_demo_stub_maxname,
        .read_only = true,
        .supports_mkdir = false,
        .supports_streaming_write = false,
        .case_sensitive = true,
    },
    .ops = &s_demo_stub_ops,
};

fn setupOrHalt() void {
    var pclka_hz: u32 = 0;
    const bcfg = Ra8BoardBringupCfg{};
    var bout = Ra8BoardBringupOut{};
    const cmod = FwClockModule{ .kind = k_fw_clock_module_uart, .index = k_ra8_board_clock_uart_console };
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok or
        fw_clock_rate_for(ra8_board_clock(), cmod, &pclka_hz) != k_ra8_ok or
        ra8_pfs_route_peripheral(s_demo_txd, k_ra8_psel_sci_async, "demo.txd") != k_ra8_ok or
        ra8_pfs_route_peripheral(s_demo_rxd, k_ra8_psel_sci_async, "demo.rxd") != k_ra8_ok)
    {
        while (true) {}
    }
    const scfg = Ra8SciCfg{
        .baud = k_demo_uart_baud,
        .data_bits = k_ra8_sci_data_8,
        .parity = k_ra8_sci_parity_none,
        .stop_bits = k_ra8_sci_stop_1,
        .pclk_hz = pclka_hz,
    };
    if (ra8_sci_init(k_demo_uart_chan, &scfg) != k_ra8_ok) {
        while (true) {}
    }
}

fn probeFat(out_fmt: *?*const Ra8IoFsfmt) u32 {
    var e = checkErr(ra8_io_blockdev_ram_init(&s_bd, &s_bstate, &s_disk, k_demo_disk_blocks, false), "blockdev init");
    if (e != k_ra8_ok) return e;
    e = checkErr(ra8_io_blockdev_as_fs_backend(&s_bd, &s_be), "fs bridge");
    if (e != k_ra8_ok) return e;
    const opts = Ra8FsFormatOpts{ .type = k_ra8_fs_type_fat12, .label = "RAIO" };
    e = checkErr(ra8_fs_format(&s_be, &opts), "format");
    if (e != k_ra8_ok) return e;
    e = checkErr(ra8_io_fsfmt_init(), "fsfmt init");
    if (e != k_ra8_ok) return e;
    e = checkErr(ra8_io_fsfmt_probe(&s_be, out_fmt), "probe fat");
    if (e != k_ra8_ok) return e;
    const fmt = out_fmt.*.?;
    if (!std.mem.eql(u8, std.mem.span(fmt.name), "fat")) return k_ra8_err_not_found;
    if (fmt.caps.read_only or !fmt.caps.supports_streaming_write) return k_ra8_err_not_supported;
    if (fmt.caps.max_name_len != k_ra8_io_fsfmt_fat_max_name_utf8) return k_ra8_err_invalid_size;
    return k_ra8_ok;
}

fn probeForeign() u32 {
    var e = checkErr(ra8_io_fsfmt_register(&s_demo_stub), "register stub");
    if (e != k_ra8_ok) return e;
    var bd = Ra8IoBlockdev{};
    var state = Ra8IoBlockdevRamState{};
    e = checkErr(ra8_io_blockdev_ram_init(&bd, &state, &s_stub_disk, k_demo_stub_blocks, false), "stub blockdev");
    if (e != k_ra8_ok) return e;
    var blk: [k_ra8_io_block_size_bytes]u8 = @splat(0);
    blk[0] = k_demo_stub_magic;
    e = checkErr(ra8_io_blockdev_write(&bd, 0, 1, &blk), "stub mark");
    if (e != k_ra8_ok) return e;
    var be = Ra8FsBackend{};
    e = checkErr(ra8_io_blockdev_as_fs_backend(&bd, &be), "stub bridge");
    if (e != k_ra8_ok) return e;
    var fmt_opt: ?*const Ra8IoFsfmt = null;
    e = checkErr(ra8_io_fsfmt_probe(&be, &fmt_opt), "probe stub");
    if (e != k_ra8_ok) return e;
    const fmt = fmt_opt.?;
    if (!std.mem.eql(u8, std.mem.span(fmt.name), "stub")) return k_ra8_err_not_found;
    if (!fmt.caps.read_only or !fmt.caps.case_sensitive) return k_ra8_err_not_supported;
    return k_ra8_ok;
}

pub fn main() void {
    ra8_log_init();
    setupOrHalt();
    _ = ra8_io_stream_uart_init(&s_uart, &s_ust, k_demo_uart_chan);
    _ = ra8_io_log_attach(&s_uart);
    demoPrint("ra8_io_fsfmt_demo: boot\r\n");

    var fat_opt: ?*const Ra8IoFsfmt = null;
    if (probeFat(&fat_opt) == k_ra8_ok and probeForeign() == k_ra8_ok) {
        const fat = fat_opt.?;
        demoPrint("ra8_io_fsfmt_demo: probed ");
        demoPrint(fat.name);
        demoPrint(" maxname=");
        _ = ra8_io_stream_put_u32(&s_uart, fat.caps.max_name_len);
        demoPrint(" + foreign stub seam PASS\r\n");
    } else {
        demoPrint("ra8_io_fsfmt_demo: FAIL\r\n");
    }
    _ = ra8_sci_flush(k_demo_uart_chan);
    while (true) {}
}
