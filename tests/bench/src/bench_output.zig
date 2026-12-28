//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig benchmark output and monotonic timing helper for `tests/bench/*`.

const std = @import("std");

pub const stdout_fd: c_int = 1;
pub const stderr_fd: c_int = 2;

pub const text_cap: usize = 65535;
pub const dec_cap: usize = 20;
pub const dec_base: usize = 10;
pub const fixed_scale: usize = 100;

pub const Status = u8;
pub const status_ok: Status = 0;
pub const status_invalid: Status = 1;
pub const status_short: Status = 2;
pub const status_error: Status = 3;

pub const Result = struct {
    status: Status = 0,
    accepted: usize = 0,
    os_error: c_int = 0,
};

pub const WriteFn = ?*const fn (
    context: ?*anyopaque,
    bytes: ?[*]const u8,
    length: usize,
) Result;

pub const Output = struct {
    write: WriteFn = null,
    context: ?*anyopaque = null,
    status: Status = 0,
    os_error: c_int = 0,
};

pub const OutputFd = struct {
    descriptor: c_int = 0,
};

pub const min_iters: u32 = 3;
pub const max_iters: u32 = 10_000_000;
pub const min_us: u32 = 100_000;
pub const ns_per_us: u32 = 1_000;
pub const ns_per_s: u32 = 1_000_000_000;
pub const bench_fixed_scale: u32 = 100;
pub const mbps_scale: u32 = 100_000;

pub fn init(output: ?*Output, write: WriteFn, context: ?*anyopaque) bool {
    const out = output orelse return false;
    if (write == null or context == null) return false;
    out.write = write;
    out.context = context;
    out.status = status_ok;
    out.os_error = 0;
    return true;
}

pub fn fdWrite(context: ?*anyopaque, bytes: ?[*]const u8, length: usize) Result {
    var result: Result = .{};
    if (context == null or (bytes == null and length != 0)) {
        result.status = status_invalid;
        return result;
    }
    const state: *const OutputFd = @ptrCast(@alignCast(context.?));
    if (state.descriptor < 0) {
        result.status = status_invalid;
        return result;
    }
    if (length == 0) {
        result.status = status_ok;
        return result;
    }
    var rc: usize = 0;
    var err_code: std.os.linux.E = .SUCCESS;
    while (true) {
        rc = std.os.linux.write(state.descriptor, @ptrCast(bytes), length);
        err_code = std.os.linux.errno(rc);
        if (err_code != .INTR) break;
    }
    if (err_code != .SUCCESS) {
        result.status = status_error;
        result.os_error = @intCast(@backingInt(err_code));
        return result;
    }
    if (rc == 0) {
        result.status = status_short;
        return result;
    }
    result.status = status_ok;
    result.accepted = rc;
    return result;
}

pub fn fdInit(output: ?*Output, state: ?*OutputFd, descriptor: c_int) bool {
    if (output == null or state == null or descriptor < 0) return false;
    state.?.descriptor = descriptor;
    return init(output, fdWrite, state);
}

pub fn latch(output: ?*Output, status: Status, os_error: c_int) Status {
    const out = output orelse return status_invalid;
    if (out.status == status_ok and status != status_ok) {
        out.status = status;
        out.os_error = os_error;
    }
    return out.status;
}

pub fn writeAll(output: ?*Output, bytes: ?[*]const u8, length: usize) Status {
    const out = output orelse return latch(output, status_invalid, 0);
    const write_fn = out.write orelse return latch(output, status_invalid, 0);
    if (bytes == null and length != 0) {
        return latch(output, status_invalid, 0);
    }
    if (out.status != status_ok) return out.status;
    var offset: usize = 0;
    while (offset < length) {
        const remaining = length - offset;
        const result = write_fn(out.context, bytes.? + offset, remaining);
        if (result.accepted > remaining) {
            return latch(output, status_invalid, result.os_error);
        }
        if (result.status != status_ok) {
            return latch(output, result.status, result.os_error);
        }
        if (result.accepted == 0) {
            return latch(output, status_short, result.os_error);
        }
        offset += result.accepted;
    }
    return status_ok;
}

pub fn writeText(output: ?*Output, text_opt: ?[]const u8) Status {
    const text = text_opt orelse return latch(output, status_invalid, 0);
    if (text.len >= text_cap) return latch(output, status_invalid, 0);
    return writeAll(output, text.ptr, text.len);
}

pub fn writeU64(output: ?*Output, value: u64) Status {
    var reversed: [dec_cap]u8 = undefined;
    var digits: usize = 0;
    var remaining = value;
    while (true) {
        reversed[digits] = @intCast('0' + (remaining % dec_base));
        remaining /= dec_base;
        digits += 1;
        if (remaining == 0) break;
    }
    var rendered: [dec_cap]u8 = undefined;
    for (0..digits) |index| {
        rendered[index] = reversed[digits - 1 - index];
    }
    return writeAll(output, &rendered, digits);
}

pub fn writeI64(output: ?*Output, value: i64) Status {
    var magnitude: u64 = @bitCast(value);
    if (value < 0) {
        const dash = "-";
        if (writeAll(output, dash.ptr, 1) != status_ok) {
            return if (output) |out| out.status else status_invalid;
        }
        magnitude = @as(u64, @intCast(-(value + 1))) + 1;
    }
    return writeU64(output, magnitude);
}

pub fn writeFixed2(output: ?*Output, hundredths: u64) Status {
    var status = writeU64(output, hundredths / fixed_scale);
    if (status == status_ok) {
        const dot = ".";
        status = writeAll(output, dot.ptr, 1);
    }
    if (status == status_ok) {
        const fraction = [_]u8{
            @intCast('0' + ((hundredths / dec_base) % dec_base)),
            @intCast('0' + (hundredths % dec_base)),
        };
        status = writeAll(output, &fraction, fraction.len);
    }
    return status;
}

pub fn nowNs() u64 {
    var ts: std.os.linux.timespec = .{ .sec = 0, .nsec = 0 };
    _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
    const sec: u64 = @bitCast(@as(i64, ts.sec));
    const nsec: u64 = @bitCast(@as(i64, ts.nsec));
    return (sec *% @as(u64, ns_per_s)) +% nsec;
}

pub fn printHeader(output: ?*Output, exe_name: ?[]const u8) Status {
    var status = writeText(output, "# ra8_bench: ");
    if (status == status_ok) status = writeText(output, exe_name);
    if (status == status_ok) status = writeText(output, "\nname,iterations,ns_per_op,MB_per_s\n");
    return status;
}

pub fn scaledRatio(numerator: u64, denominator: u64, scale: u64) u64 {
    if (denominator == 0) return 0;
    const wide_num: u128 = @as(u128, numerator) * @as(u128, scale);
    const wide_den: u128 = denominator;
    const quotient: u128 = wide_num / wide_den;
    const remainder: u128 = wide_num % wide_den;
    const rounded: u128 = if (remainder * 2 >= wide_den) quotient + 1 else quotient;
    if (rounded >= std.math.maxInt(u64)) return std.math.maxInt(u64);
    return @intCast(rounded);
}

pub fn report(
    output: ?*Output,
    name: ?[]const u8,
    iters: u64,
    elapsed_ns: u64,
    bytes_per_iter: u64,
) Status {
    const ns_per_op = scaledRatio(elapsed_ns, iters, bench_fixed_scale);
    var mb_per_s: u64 = 0;
    if (bytes_per_iter > 0 and elapsed_ns > 0 and iters <= (std.math.maxInt(u64) / bytes_per_iter)) {
        mb_per_s = scaledRatio(iters * bytes_per_iter, elapsed_ns, mbps_scale);
    }
    var status = writeText(output, name);
    if (status == status_ok) status = writeText(output, ",");
    if (status == status_ok) status = writeU64(output, iters);
    if (status == status_ok) status = writeText(output, ",");
    if (status == status_ok) status = writeFixed2(output, ns_per_op);
    if (status == status_ok) status = writeText(output, ",");
    if (status == status_ok) status = writeFixed2(output, mb_per_s);
    if (status == status_ok) status = writeText(output, "\n");
    return status;
}
