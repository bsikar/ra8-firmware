//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `fw_diag`: zero-heap interactive diagnostics shell
//! (`RA8FW-1812`) over a pluggable service vtable.

pub const services = @import("services.zig");
pub const commands = @import("commands.zig");
pub const shell = @import("shell.zig");
pub const ra8_uart_transport = @import("ra8_uart_transport.zig");

pub const Shell = shell.Shell;
pub const Services = services.Services;
pub const Output = services.Output;
pub const SciUartTransport = ra8_uart_transport.SciUartTransport;
pub const StreamTransport = ra8_uart_transport.StreamTransport;
pub const ByteStreamAdapter = ra8_uart_transport.ByteStreamAdapter;
pub const Ra8IoStreamAdapter = ra8_uart_transport.Ra8IoStreamAdapter;

const std = @import("std");

test {
    std.testing.refAllDecls(@This());
}

const fw_diag = @This();
const fw_log = @import("fw_log");

const MockBackend = struct {
    reboot_called: bool = false,
    reboot_mode: fw_diag.services.RebootMode = .normal,
    ping_calls: u16 = 0,

    fn listTasks(_: ?*anyopaque, out: []fw_diag.services.TaskInfo) usize {
        if (out.len < 2) return 0;
        out[0] = .{
            .id = 1,
            .name_len = 4,
            .name_buf = fw_diag.services.TaskInfo.initName("idle"),
            .state = .ready,
            .priority = 31,
            .stack_used = 256,
            .stack_size = 1024,
            .cpu_ticks = 900,
            .cpu_permille = 150,
        };
        out[1] = .{
            .id = 2,
            .name_len = 7,
            .name_buf = fw_diag.services.TaskInfo.initName("net_rx"),
            .state = .running,
            .priority = 5,
            .stack_used = 1200,
            .stack_size = 4096,
            .cpu_ticks = 4500,
            .cpu_permille = 725,
        };
        return 2;
    }

    fn memStats(_: ?*anyopaque) fw_diag.services.MemStats {
        return .{
            .sram_total = 1_048_576,
            .sram_used = 262_144,
            .sram_free = 786_432,
            .sram_peak = 310_000,
            .pool_total = 65_536,
            .pool_used = 16_384,
            .heap_bytes = 0,
        };
    }

    fn listMounts(_: ?*anyopaque, out: []fw_diag.services.FsStat) usize {
        if (out.len < 1) return 0;
        var fs = fw_diag.services.FsStat{
            .total_bytes = 16_777_216,
            .used_bytes = 4_194_304,
            .free_bytes = 12_582_912,
            .block_size = 4096,
        };
        @memcpy(fs.mount_buf[0..5], "/data");
        fs.mount_len = 5;
        @memcpy(fs.fs_type_buf[0..7], "littlefs"[0..7]);
        fs.fs_type_len = 7;
        out[0] = fs;
        return 1;
    }

    fn listDir(_: ?*anyopaque, path: []const u8, out: []fw_diag.services.DirEntry) fw_diag.services.ServiceError!usize {
        if (!std.mem.eql(u8, path, "/") and !std.mem.eql(u8, path, "/data")) {
            return error.NotFound;
        }
        if (out.len < 2) return 0;
        var d0 = fw_diag.services.DirEntry{ .is_dir = true, .size = 0 };
        @memcpy(d0.name_buf[0..4], "logs");
        d0.name_len = 4;
        var d1 = fw_diag.services.DirEntry{ .is_dir = false, .size = 18 };
        @memcpy(d1.name_buf[0..10], "config.txt");
        d1.name_len = 10;
        out[0] = d0;
        out[1] = d1;
        return 2;
    }

    fn readFile(_: ?*anyopaque, path: []const u8, offset: u64, out: []u8) fw_diag.services.ServiceError!usize {
        if (!std.mem.eql(u8, path, "/data/config.txt")) return error.NotFound;
        const content = "mode=release\nlog=info\n";
        if (offset >= content.len) return 0;
        const off: usize = @intCast(offset);
        const n: usize = @min(content.len - off, out.len);
        @memcpy(out[0..n], content[off .. off + n]);
        return n;
    }

    fn ping(ctx: ?*anyopaque, ip: [4]u8, seq: u16, _: u32) fw_diag.services.ServiceError!fw_diag.services.PingResult {
        const self: *MockBackend = @ptrCast(@alignCast(ctx.?));
        self.ping_calls += 1;
        return .{
            .reachable = (ip[0] == 10 and ip[3] == 1),
            .rtt_us = 420 + @as(u32, seq) * 10,
            .ttl = 64,
            .seq = seq,
        };
    }

    fn listSockets(_: ?*anyopaque, out: []fw_diag.services.SocketInfo) usize {
        if (out.len < 1) return 0;
        var s = fw_diag.services.SocketInfo{
            .proto = .tcp,
            .local_ip = .{ 10, 0, 0, 2 },
            .local_port = 443,
            .remote_ip = .{ 10, 0, 0, 1 },
            .remote_port = 51000,
        };
        @memcpy(s.state_buf[0..11], "ESTABLISHED");
        s.state_len = 11;
        out[0] = s;
        return 1;
    }

    fn reboot(ctx: ?*anyopaque, mode: fw_diag.services.RebootMode) fw_diag.services.ServiceError!void {
        const self: *MockBackend = @ptrCast(@alignCast(ctx.?));
        self.reboot_called = true;
        self.reboot_mode = mode;
    }

    fn services(self: *MockBackend, logger: *const fw_log.RingLog(16)) fw_diag.Services {
        return .{
            .ctx = self,
            .listTasksFn = listTasks,
            .memStatsFn = memStats,
            .listMountsFn = listMounts,
            .listDirFn = listDir,
            .readFileFn = readFile,
            .pingFn = ping,
            .listSocketsFn = listSockets,
            .dmesgCtx = @constCast(logger),
            .readDmesgFn = fw_diag.services.ringLogDmesgCallback(fw_log.RingLog(16)),
            .rebootFn = reboot,
        };
    }
};

test "all 10 diagnostics shell commands execute cleanly without heap" {
    var logger = fw_log.RingLog(16).init(.debug);
    _ = logger.log(1_000_000, .info, .kernel, 0, "shell ready");
    _ = logger.log(2_000_000, .warn, .net, 2, "dhcp renewed");

    var backend = MockBackend{};
    var cap = fw_diag.services.FixedBufferOutput(4096){};
    var sh = fw_diag.Shell.init(backend.services(&logger), cap.output(), .{ .echo = false });

    // ps
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("ps"));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "net_rx") != null);

    // top (net_rx at 72.5% must appear before idle at 15.0%)
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("top -n 1"));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "72.5%") != null);
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "idle") == null);

    // mem
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("mem"));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "heap=0") != null);

    // df
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("df"));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "/data") != null);
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "25%") != null);

    // ls
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("ls /data"));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "logs/") != null);
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "config.txt") != null);

    // cat
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("cat /data/config.txt"));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "mode=release") != null);

    // ping
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("ping 10.0.0.1 -c 2"));
    try std.testing.expectEqual(@as(u16, 2), backend.ping_calls);
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "loss=0%") != null);

    // netstat
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("netstat"));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "ESTABLISHED") != null);

    // dmesg
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("dmesg -n 1"));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "dhcp renewed") != null);
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "shell ready") == null);

    // reboot
    cap.reset();
    try std.testing.expectEqual(@as(u8, 0), sh.execLine("reboot --bootloader"));
    try std.testing.expect(backend.reboot_called);
    try std.testing.expectEqual(fw_diag.services.RebootMode.bootloader, backend.reboot_mode);
}
