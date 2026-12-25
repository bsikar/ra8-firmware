//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap built-in diagnostics commands (`RA8FW-1812`):
//! `ps`, `top`, `mem`, `df`, `ls`, `cat`, `ping`, `netstat`, `dmesg`, `reboot`, `help`.

const std = @import("std");
const services = @import("services.zig");

const Services = services.Services;
const Output = services.Output;

pub const exit_ok: u8 = 0;
pub const exit_err: u8 = 1;
pub const exit_usage: u8 = 2;
pub const exit_unknown: u8 = 127;

pub fn dispatch(argv: []const []const u8, svc: *const Services, out: *const Output) u8 {
    if (argv.len == 0) return exit_ok;
    const cmd = argv[0];
    const args = argv[1..];

    if (std.mem.eql(u8, cmd, "help") or std.mem.eql(u8, cmd, "?")) return cmdHelp(out);
    if (std.mem.eql(u8, cmd, "ps")) return cmdPs(args, svc, out);
    if (std.mem.eql(u8, cmd, "top")) return cmdTop(args, svc, out);
    if (std.mem.eql(u8, cmd, "mem")) return cmdMem(args, svc, out);
    if (std.mem.eql(u8, cmd, "df")) return cmdDf(args, svc, out);
    if (std.mem.eql(u8, cmd, "ls")) return cmdLs(args, svc, out);
    if (std.mem.eql(u8, cmd, "cat")) return cmdCat(args, svc, out);
    if (std.mem.eql(u8, cmd, "ping")) return cmdPing(args, svc, out);
    if (std.mem.eql(u8, cmd, "netstat")) return cmdNetstat(args, svc, out);
    if (std.mem.eql(u8, cmd, "dmesg")) return cmdDmesg(args, svc, out);
    if (std.mem.eql(u8, cmd, "reboot")) return cmdReboot(args, svc, out);

    out.print("unknown command: {s} (try 'help')\r\n", .{cmd});
    return exit_unknown;
}

fn cmdHelp(out: *const Output) u8 {
    out.writeAll(
        "Commands:\r\n" ++
            "  ps                        list RTOS tasks\r\n" ++
            "  top [-n N]                show tasks sorted by CPU usage\r\n" ++
            "  mem                       show SRAM and static pool usage\r\n" ++
            "  df                        show mounted filesystem stats\r\n" ++
            "  ls [PATH]                 list directory entries\r\n" ++
            "  cat PATH [-n BYTES]       print file contents\r\n" ++
            "  ping A.B.C.D [-c COUNT]   send ICMP echo probes\r\n" ++
            "  netstat                   list active TCP/UDP sockets\r\n" ++
            "  dmesg [-n N]              dump kernel ring log\r\n" ++
            "  reboot [--bootloader|--safe]  reboot target\r\n" ++
            "  help                      show this summary\r\n",
    );
    return exit_ok;
}

fn cmdPs(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    if (args.len != 0) {
        out.writeAll("usage: ps\r\n");
        return exit_usage;
    }
    const list_fn = svc.listTasksFn orelse {
        out.writeAll("ps: service unavailable\r\n");
        return exit_err;
    };
    var tasks: [32]services.TaskInfo = undefined;
    const count = list_fn(svc.ctx, &tasks);

    out.writeAll("ID    STATE PRIO  STACK        NAME\r\n");
    for (tasks[0..count]) |*t| {
        out.print("{d: <5} {s}  {d: <5} {d: >5}/{d: <6} {s}\r\n", .{
            t.id,
            t.state.label(),
            t.priority,
            t.stack_used,
            t.stack_size,
            t.name(),
        });
    }
    return exit_ok;
}

fn cmdTop(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    var limit: usize = 16;
    if (args.len == 2 and std.mem.eql(u8, args[0], "-n")) {
        limit = std.fmt.parseInt(usize, args[1], 10) catch {
            out.writeAll("usage: top [-n N]\r\n");
            return exit_usage;
        };
    } else if (args.len != 0) {
        out.writeAll("usage: top [-n N]\r\n");
        return exit_usage;
    }
    const list_fn = svc.listTasksFn orelse {
        out.writeAll("top: service unavailable\r\n");
        return exit_err;
    };

    var tasks: [32]services.TaskInfo = undefined;
    const count = list_fn(svc.ctx, &tasks);

    // Deterministic insertion sort by cpu_permille descending, then cpu_ticks descending.
    var i: usize = 1;
    while (i < count) : (i += 1) {
        const key = tasks[i];
        var j: usize = i;
        while (j > 0 and taskOutranks(&key, &tasks[j - 1])) : (j -= 1) {
            tasks[j] = tasks[j - 1];
        }
        tasks[j] = key;
    }

    const show: usize = @min(count, limit);
    out.writeAll("ID    CPU%   TICKS        STATE NAME\r\n");
    for (tasks[0..show]) |*t| {
        const whole = t.cpu_permille / 10;
        const frac = t.cpu_permille % 10;
        out.print("{d: <5} {d: >3}.{d}% {d: <12} {s}  {s}\r\n", .{
            t.id,
            whole,
            frac,
            t.cpu_ticks,
            t.state.label(),
            t.name(),
        });
    }
    return exit_ok;
}

fn taskOutranks(a: *const services.TaskInfo, b: *const services.TaskInfo) bool {
    if (a.cpu_permille != b.cpu_permille) return a.cpu_permille > b.cpu_permille;
    if (a.cpu_ticks != b.cpu_ticks) return a.cpu_ticks > b.cpu_ticks;
    return a.id < b.id;
}

fn cmdMem(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    if (args.len != 0) {
        out.writeAll("usage: mem\r\n");
        return exit_usage;
    }
    const mem_fn = svc.memStatsFn orelse {
        out.writeAll("mem: service unavailable\r\n");
        return exit_err;
    };
    const m = mem_fn(svc.ctx);
    const pct: u32 = if (m.sram_total > 0) (m.sram_used * 100) / m.sram_total else 0;
    out.print("SRAM: total={d} used={d} ({d}%) free={d} peak={d}\r\n", .{
        m.sram_total,
        m.sram_used,
        pct,
        m.sram_free,
        m.sram_peak,
    });
    out.print("POOL: total={d} used={d} heap={d}\r\n", .{
        m.pool_total,
        m.pool_used,
        m.heap_bytes,
    });
    return exit_ok;
}

fn cmdDf(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    if (args.len != 0) {
        out.writeAll("usage: df\r\n");
        return exit_usage;
    }
    const mounts_fn = svc.listMountsFn orelse {
        out.writeAll("df: service unavailable\r\n");
        return exit_err;
    };
    var mounts: [8]services.FsStat = undefined;
    const count = mounts_fn(svc.ctx, &mounts);

    out.writeAll("MOUNT        TYPE     TOTAL       USED        FREE        USE%\r\n");
    for (mounts[0..count]) |*fs| {
        const pct: u64 = if (fs.total_bytes > 0) (fs.used_bytes * 100) / fs.total_bytes else 0;
        out.print("{s: <12} {s: <8} {d: <11} {d: <11} {d: <11} {d}%\r\n", .{
            fs.mount(),
            fs.fsType(),
            fs.total_bytes,
            fs.used_bytes,
            fs.free_bytes,
            pct,
        });
    }
    return exit_ok;
}

fn cmdLs(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    if (args.len > 1) {
        out.writeAll("usage: ls [PATH]\r\n");
        return exit_usage;
    }
    const list_dir = svc.listDirFn orelse {
        out.writeAll("ls: service unavailable\r\n");
        return exit_err;
    };
    const path = if (args.len == 1) args[0] else "/";
    var entries: [32]services.DirEntry = undefined;
    const count = list_dir(svc.ctx, path, &entries) catch |err| {
        out.print("ls: {s}: {s}\r\n", .{ path, @errorName(err) });
        return exit_err;
    };
    for (entries[0..count]) |*e| {
        if (e.is_dir) {
            out.print("<DIR>      {s}/\r\n", .{e.name()});
        } else {
            out.print("{d: >10} {s}\r\n", .{ e.size, e.name() });
        }
    }
    return exit_ok;
}

fn cmdCat(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    if (args.len == 0 or args.len == 2 or args.len > 3) {
        out.writeAll("usage: cat PATH [-n BYTES]\r\n");
        return exit_usage;
    }
    var max_bytes: usize = 4096;
    if (args.len == 3) {
        if (!std.mem.eql(u8, args[1], "-n")) {
            out.writeAll("usage: cat PATH [-n BYTES]\r\n");
            return exit_usage;
        }
        max_bytes = std.fmt.parseInt(usize, args[2], 10) catch {
            out.writeAll("cat: invalid byte count\r\n");
            return exit_usage;
        };
    }
    const read_fn = svc.readFileFn orelse {
        out.writeAll("cat: service unavailable\r\n");
        return exit_err;
    };
    const path = args[0];
    var buf: [128]u8 = undefined;
    var offset: u64 = 0;
    var remaining: usize = max_bytes;
    var last_byte: u8 = '\n';

    while (remaining > 0) {
        const want: usize = @min(buf.len, remaining);
        const got = read_fn(svc.ctx, path, offset, buf[0..want]) catch |err| {
            out.print("cat: {s}: {s}\r\n", .{ path, @errorName(err) });
            return exit_err;
        };
        if (got == 0) break;
        out.writeAll(buf[0..got]);
        last_byte = buf[got - 1];
        offset += got;
        remaining -= got;
    }
    if (offset > 0 and last_byte != '\n') {
        out.writeAll("\r\n");
    }
    return exit_ok;
}

fn cmdPing(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    if (args.len == 0 or args.len == 2 or args.len > 3) {
        out.writeAll("usage: ping A.B.C.D [-c COUNT]\r\n");
        return exit_usage;
    }
    const ip = parseIpv4(args[0]) orelse {
        out.print("ping: invalid IPv4 address '{s}'\r\n", .{args[0]});
        return exit_usage;
    };
    var count: u16 = 3;
    if (args.len == 3) {
        if (!std.mem.eql(u8, args[1], "-c")) {
            out.writeAll("usage: ping A.B.C.D [-c COUNT]\r\n");
            return exit_usage;
        }
        count = std.fmt.parseInt(u16, args[2], 10) catch {
            out.writeAll("ping: invalid count\r\n");
            return exit_usage;
        };
        if (count == 0 or count > 8) {
            out.writeAll("ping: count must be 1..8\r\n");
            return exit_usage;
        }
    }
    const ping_fn = svc.pingFn orelse {
        out.writeAll("ping: service unavailable\r\n");
        return exit_err;
    };

    var received: u16 = 0;
    var seq: u16 = 1;
    while (seq <= count) : (seq += 1) {
        const res = ping_fn(svc.ctx, ip, seq, 1000) catch |err| {
            out.print("seq={d} error={s}\r\n", .{ seq, @errorName(err) });
            continue;
        };
        if (res.reachable) {
            received += 1;
            out.print("reply from {d}.{d}.{d}.{d}: seq={d} ttl={d} time={d}us\r\n", .{
                ip[0], ip[1], ip[2], ip[3], res.seq, res.ttl, res.rtt_us,
            });
        } else {
            out.print("timeout from {d}.{d}.{d}.{d}: seq={d}\r\n", .{
                ip[0], ip[1], ip[2], ip[3], seq,
            });
        }
    }
    out.print("ping stats: tx={d} rx={d} loss={d}%\r\n", .{
        count,
        received,
        ((count - received) * 100) / count,
    });
    return if (received > 0) exit_ok else exit_err;
}

fn cmdNetstat(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    if (args.len != 0) {
        out.writeAll("usage: netstat\r\n");
        return exit_usage;
    }
    const list_fn = svc.listSocketsFn orelse {
        out.writeAll("netstat: service unavailable\r\n");
        return exit_err;
    };
    var sockets: [24]services.SocketInfo = undefined;
    const count = list_fn(svc.ctx, &sockets);

    out.writeAll("PROTO LOCAL                 REMOTE                STATE\r\n");
    for (sockets[0..count]) |*s| {
        var lbuf: [24]u8 = undefined;
        var rbuf: [24]u8 = undefined;
        const local = std.fmt.bufPrint(&lbuf, "{d}.{d}.{d}.{d}:{d}", .{
            s.local_ip[0], s.local_ip[1], s.local_ip[2], s.local_ip[3], s.local_port,
        }) catch "?";
        const remote = std.fmt.bufPrint(&rbuf, "{d}.{d}.{d}.{d}:{d}", .{
            s.remote_ip[0], s.remote_ip[1], s.remote_ip[2], s.remote_ip[3], s.remote_port,
        }) catch "?";
        out.print("{s: <5} {s: <21} {s: <21} {s}\r\n", .{
            s.proto.label(),
            local,
            remote,
            s.state(),
        });
    }
    return exit_ok;
}

fn cmdDmesg(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    var limit: usize = 64;
    if (args.len == 2 and std.mem.eql(u8, args[0], "-n")) {
        limit = std.fmt.parseInt(usize, args[1], 10) catch {
            out.writeAll("usage: dmesg [-n N]\r\n");
            return exit_usage;
        };
    } else if (args.len != 0) {
        out.writeAll("usage: dmesg [-n N]\r\n");
        return exit_usage;
    }
    const read_dmesg = svc.readDmesgFn orelse {
        out.writeAll("dmesg: service unavailable\r\n");
        return exit_err;
    };
    const dmesg_ctx = if (svc.dmesgCtx != null) svc.dmesgCtx else svc.ctx;

    var entries: [64]services.DmesgEntry = undefined;
    const count = read_dmesg(dmesg_ctx, 0, &entries);
    const start: usize = if (count > limit) count - limit else 0;
    for (entries[start..count]) |*e| {
        const secs = e.timestamp_us / 1_000_000;
        const usecs = e.timestamp_us % 1_000_000;
        out.print("[{d: >5}.{d:0>6}] [{s}] [{s: <7}] [t:{d:0>4}] {s}\r\n", .{
            secs,
            usecs,
            e.level.label(),
            e.subsys(),
            e.task_id,
            e.message(),
        });
    }
    return exit_ok;
}

fn cmdReboot(args: []const []const u8, svc: *const Services, out: *const Output) u8 {
    var mode: services.RebootMode = .normal;
    if (args.len == 1) {
        if (std.mem.eql(u8, args[0], "--bootloader")) {
            mode = .bootloader;
        } else if (std.mem.eql(u8, args[0], "--safe")) {
            mode = .safe_mode;
        } else {
            out.writeAll("usage: reboot [--bootloader | --safe]\r\n");
            return exit_usage;
        }
    } else if (args.len > 1) {
        out.writeAll("usage: reboot [--bootloader | --safe]\r\n");
        return exit_usage;
    }
    const reboot_fn = svc.rebootFn orelse {
        out.writeAll("reboot: service unavailable\r\n");
        return exit_err;
    };
    out.print("rebooting ({s})...\r\n", .{mode.label()});
    reboot_fn(svc.ctx, mode) catch |err| {
        out.print("reboot failed: {s}\r\n", .{@errorName(err)});
        return exit_err;
    };
    return exit_ok;
}

pub fn parseIpv4(text: []const u8) ?[4]u8 {
    var octets: [4]u8 = undefined;
    var it = std.mem.splitScalar(u8, text, '.');
    for (&octets) |*dst| {
        const part = it.next() orelse return null;
        if (part.len == 0 or part.len > 3) return null;
        dst.* = std.fmt.parseInt(u8, part, 10) catch return null;
    }
    if (it.next() != null) return null;
    return octets;
}

test "parseIpv4 accepts valid addresses and rejects malformed ones" {
    try std.testing.expectEqual([4]u8{ 192, 168, 1, 10 }, parseIpv4("192.168.1.10").?);
    try std.testing.expectEqual([4]u8{ 0, 0, 0, 0 }, parseIpv4("0.0.0.0").?);
    try std.testing.expect(parseIpv4("256.0.0.1") == null);
    try std.testing.expect(parseIpv4("1.2.3") == null);
    try std.testing.expect(parseIpv4("1.2.3.4.5") == null);
    try std.testing.expect(parseIpv4("1.2..4") == null);
}

test "unavailable services return deterministic error instead of crashing" {
    const empty_svc = Services{};
    var cap = services.FixedBufferOutput(256){};
    const out = cap.output();
    try std.testing.expectEqual(exit_err, dispatch(&.{"ps"}, &empty_svc, &out));
    try std.testing.expect(std.mem.indexOf(u8, cap.slice(), "service unavailable") != null);
    try std.testing.expectEqual(exit_unknown, dispatch(&.{"nosuch"}, &empty_svc, &out));
}

test "inline diag taskOutranks breaks ties by cpu_permille, cpu_ticks, then id" {
    const high_cpu = services.TaskInfo{ .id = 5, .cpu_ticks = 10, .cpu_permille = 500 };
    const low_cpu = services.TaskInfo{ .id = 1, .cpu_ticks = 999, .cpu_permille = 200 };
    const tie_ticks_hi = services.TaskInfo{ .id = 4, .cpu_ticks = 50, .cpu_permille = 500 };
    const tie_id_lo = services.TaskInfo{ .id = 2, .cpu_ticks = 10, .cpu_permille = 500 };
    try std.testing.expect(taskOutranks(&high_cpu, &low_cpu));
    try std.testing.expect(!taskOutranks(&low_cpu, &high_cpu));
    try std.testing.expect(taskOutranks(&tie_ticks_hi, &high_cpu));
    try std.testing.expect(taskOutranks(&tie_id_lo, &high_cpu));
}
