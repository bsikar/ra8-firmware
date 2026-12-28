//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the IRQ, window, erase/write, blank-check and status parts of
//! ra8_flash (RA8FW-758). Logic is in
//! internal/flash_irq.zig. ra8_flash still owns g_flash_rt, tag,
//! the block primitives and the soft-window check.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const flash = @import("internal/flash.zig");
const fi = @import("internal/flash_irq.zig");

const ok = common.ok;
const hosted = builtin.os.tag != .freestanding;
const world_ns: u8 = 0;

const Callback = *const fn (ev: *const fi.Event) callconv(.c) void;

/// ra8_flash_runtime_t.
const Runtime = extern struct {
    cb: ?Callback,
    user_ctx: ?*anyopaque,
    initialized: bool,
    prefetch_on: bool,
    win_low: usize,
    win_high: usize,
};

comptime {
    if (@offsetOf(Runtime, "initialized") != 2 * @sizeOf(usize)) @compileError("ra8_flash_runtime_t layout");
    if (@offsetOf(Runtime, "win_low") != 3 * @sizeOf(usize)) @compileError("ra8_flash_runtime_t layout");
}

inline fn ra8_flash_rt_ptr() *Runtime {
    return @ptrCast(@alignCast(@import("flash.zig").ra8_flash_rt_slot.ptr()));
}
const tag: [:0]const u8 = "FLASH";
inline fn ra8_flash_erase_block(_p0: u32, _p1: u8) u16 {
    const target = @import("flash.zig").ra8_flash_erase_block;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_flash_write_block(_p0: u32, _p1: [*]const u8, _p2: u32, _p3: u8) u16 {
    const target = @import("flash.zig").ra8_flash_write_block;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}

const Hw = common.FixedMmio(fi.base);
const hw = Hw{};

const Sink = struct {
    pub fn deliver(_: Sink, s: u8, fault_addr: u32, status_word: u32) void {
        const cb = ra8_flash_rt_ptr().*.cb orelse return;
        const ev = fi.Event{ .src = s, .fault_addr = fault_addr, .status_word = status_word, .user_ctx = ra8_flash_rt_ptr().*.user_ctx };
        cb(&ev);
    }
};

fn logError(msg: [:0]const u8) void {
    common.logError(tag, msg);
}

/// RA8_RETURN_ON_ERROR: the message, then "Error" with the code.
fn failed(err: u16, msg: [:0]const u8) bool {
    if (err == ok) return false;
    logError(msg);
    common.logErrorVal(tag, "Error", err);
    return true;
}

pub fn ra8_flash_set_irq_enable(s: u8, enable: bool) u16 {
    if (s >= fi.src.count) return common.err_invalid_arg;
    return if (fi.setIrq(hw, s, enable)) ok else common.err_invalid_arg;
}

pub fn ra8_flash_callback_set(cb: ?Callback, user_ctx: ?*anyopaque) u16 {
    ra8_flash_rt_ptr().*.cb = cb;
    ra8_flash_rt_ptr().*.user_ctx = user_ctx;
    return ok;
}

pub fn ra8_flash_dispatch_isr() u32 {
    return fi.dispatch(hw, Sink{}, hosted);
}

pub fn ra8_flash_set_window(low: usize, high: usize) u16 {
    if (low == 0 and high == 0) {
        ra8_flash_rt_ptr().*.win_low = 0;
        ra8_flash_rt_ptr().*.win_high = 0;
        return ok;
    }
    if (low >= high) return common.err_invalid_arg;
    ra8_flash_rt_ptr().*.win_low = low;
    ra8_flash_rt_ptr().*.win_high = high;
    return ok;
}

fn validateRange(address: usize, total_len: u64) u16 {
    if (!fi.codeRangeOk(address, total_len)) return common.err_invalid_arg;
    if (!flash.windowAllows(address, @truncate(total_len), ra8_flash_rt_ptr().*.win_low, ra8_flash_rt_ptr().*.win_high)) return common.err_out_of_range;
    return ok;
}

pub fn ra8_flash_erase(address: usize, num_blocks: u32) u16 {
    if (!ra8_flash_rt_ptr().*.initialized) {
        logError("flash_erase before init");
        return common.err_not_initialized;
    }
    if (num_blocks == 0) return common.err_invalid_arg;
    const v = validateRange(address, @as(u64, num_blocks) * fi.block_size);
    if (failed(v, "flash_erase: validate")) return v;
    var cur = address;
    for (0..num_blocks) |_| {
        const err = ra8_flash_erase_block(@truncate(cur), world_ns);
        if (err != ok) return err;
        cur += fi.block_size;
    }
    return ok;
}

pub fn ra8_flash_write(address: usize, src: ?[*]const u8, len: u32) u16 {
    const data = src orelse {
        logError("src must not be nullptr");
        return common.err_null_ptr;
    };
    if (!ra8_flash_rt_ptr().*.initialized) {
        logError("flash_write before init");
        return common.err_not_initialized;
    }
    if (len == 0 or len % fi.write_size != 0) return common.err_invalid_arg;
    const v = validateRange(address, len);
    if (failed(v, "flash_write: validate")) return v;
    var i: u32 = 0;
    while (i < len / fi.write_size) : (i += 1) {
        const o = i * fi.write_size;
        const err = ra8_flash_write_block(@truncate(address + o), data + o, fi.write_size, world_ns);
        if (err != ok) return err;
    }
    return ok;
}

pub fn ra8_flash_blank_check(address: usize, len: u32, out_blank: ?*bool) u16 {
    const out = out_blank orelse {
        logError("out_blank must not be nullptr");
        return common.err_null_ptr;
    };
    if (len == 0) return common.err_invalid_arg;
    if (!fi.blankRegionOk(address, len)) return common.err_invalid_arg;
    const p: [*]const volatile u8 = @ptrFromInt(address);
    var blank = true;
    for (0..len) |i| {
        if (p[i] != 0xFF) {
            blank = false;
            break;
        }
    }
    out.* = blank;
    return ok;
}

pub fn ra8_flash_status(out: ?*fi.Status) u16 {
    const o = out orelse {
        logError("out must not be nullptr");
        return common.err_null_ptr;
    };
    const mrcps = hw.read8(fi.off.mrcps);
    const mastat = hw.read8(fi.off.mastat);
    const mentryr = hw.read16(fi.off.mentryr);
    const mstatr = hw.read32(fi.off.mstatr);
    const prot0 = hw.read16(fi.off.mrcbprot0);
    const prot1 = hw.read16(fi.off.mrcbprot1);
    o.* = fi.decodeStatus(mrcps, mastat, mentryr, mstatr, prot0, prot1);
    return ok;
}
