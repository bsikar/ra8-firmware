//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the Arm ethos-u-core-driver adapter over ra8_npu
//! (internal/ethosu.zig, RA8FW-573). Built as its own object in
//! libra8_hal.a, so only an image that calls ethosu_* (the RA8P1 TFLite
//! Ethos-U operator) pulls it in.

const common = @import("hal_common.zig");
const shim = @import("internal/ethosu.zig");

const tag = "ETHOSU";
const ret_ok: i32 = 0;
const ret_err: i32 = -1;

inline fn ra8_npu_init() u16 {
    if (comptime @import("builtin").is_test) {
        const ext = @extern(*const fn () callconv(.c) u16, .{ .name = "ra8_npu_init" });
        return ext();
    }
    const target = @import("npu.zig").ra8_npu_init;
    return common.coerceRet(u16, target());
}
inline fn ra8_npu_submit(_p0: *const shim.Job) u16 {
    if (comptime @import("builtin").is_test) {
        const ext = @extern(*const fn (*const shim.Job) callconv(.c) u16, .{ .name = "ra8_npu_submit" });
        return ext(_p0);
    }
    const target = @import("npu.zig").ra8_npu_submit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_npu_run() u16 {
    if (comptime @import("builtin").is_test) {
        const ext = @extern(*const fn () callconv(.c) u16, .{ .name = "ra8_npu_run" });
        return ext();
    }
    const target = @import("npu.zig").ra8_npu_run;
    return common.coerceRet(u16, target());
}
inline fn ra8_npu_wait() u16 {
    if (comptime @import("builtin").is_test) {
        const ext = @extern(*const fn () callconv(.c) u16, .{ .name = "ra8_npu_wait" });
        return ext();
    }
    const target = @import("npu.zig").ra8_npu_wait;
    return common.coerceRet(u16, target());
}

/// The single persistent NPU context every reserve hands out.
var driver: shim.Driver = .{};
var ready: bool = false;

/// `struct ethosu_driver* ethosu_reserve_driver(void)`.
pub fn ethosu_reserve_driver() ?*shim.Driver {
    if (!ready) {
        if (ra8_npu_init() != common.ok) {
            common.logError(tag, "reserve: npu_init failed");
            return null;
        }
        ready = true;
    }
    driver.reserved = true;
    return &driver;
}

/// `int ethosu_invoke_v3(...)`. base_addr_size and user_arg have no
/// analogue in the ra8_npu job model.
pub fn ethosu_invoke_v3(
    drv: ?*shim.Driver,
    custom_data_ptr: ?*const anyopaque,
    custom_data_size: i32,
    base_addr: ?[*]const u64,
    base_addr_size: ?[*]const usize,
    num_base_addr: i32,
    user_arg: ?*anyopaque,
) i32 {
    _ = base_addr_size;
    _ = user_arg;
    const args = shim.Invoke{
        .drv = drv,
        .cmd = custom_data_ptr,
        .size = custom_data_size,
        .bases = base_addr,
        .count = num_base_addr,
    };
    shim.check(args) catch |e| {
        common.logError(tag, shim.message(e));
        return ret_err;
    };
    const job = shim.buildJob(args);
    if (ra8_npu_submit(&job) != common.ok) return fail("invoke: submit");
    if (ra8_npu_run() != common.ok) return fail("invoke: run");
    if (ra8_npu_wait() != common.ok) return fail("invoke: wait");
    return ret_ok;
}

/// `void ethosu_release_driver(struct ethosu_driver*)`. The NPU stays
/// initialised so the next reserve re-hands the same context.
pub fn ethosu_release_driver(drv: ?*shim.Driver) void {
    const d = drv orelse {
        common.logError(tag, "release: null driver");
        return;
    };
    d.reserved = false;
}

fn fail(msg: [:0]const u8) i32 {
    common.logError(tag, msg);
    return ret_err;
}
