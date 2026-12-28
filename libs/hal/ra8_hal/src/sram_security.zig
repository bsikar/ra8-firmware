//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the SRAM attribution setters and ECC error handlers
//! (internal/sram_security.zig, RA8FW-554). Built as its own object in
//! libra8_hal.a (RA8FW-542). The g_sram_on_error* globals keep their C
//! names because ra8_sram_internal declares them.

const common = @import("hal_common.zig");
const sec = @import("internal/sram_security.zig");
const val_ok = common.ok;
const val_err_invalid_arg = common.err_invalid_arg;
const val_err_null_ptr = common.err_null_ptr;
const ra8_log_emit_error = common.logError;

/// `ra8_sram_error_fn_t`.
const ErrFn = *const fn (ctx: ?*anyopaque, bank: u8, is_2bit: bool, err_addr: usize) callconv(.c) void;

inline fn ra8_sram_get_status(_p0: *sec.Status) u16 {
    const target = @import("sram.zig").ra8_sram_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}

const tag = "SRAM";
const none: [sec.bank_count]?ErrFn = @splat(null);
const no_ctx: [sec.bank_count]?*anyopaque = @splat(null);

pub const ra8_sram_on_error_slot = common.SharedVar(?ErrFn, "__ra8_hal_sram_security_ra8_sram_on_error", null);
pub const ra8_sram_on_error_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_sram_security_ra8_sram_on_error_ctx", null);
pub const ra8_sram_on_error_bank_slot = common.SharedVar([sec.bank_count]?ErrFn, "__ra8_hal_sram_security_ra8_sram_on_error_bank", none);
pub const ra8_sram_on_error_bank_ctx_slot = common.SharedVar([sec.bank_count]?*anyopaque, "__ra8_hal_sram_security_ra8_sram_on_error_bank_ctx", no_ctx);

fn cpscu() *volatile sec.Cpscu {
    return @ptrFromInt(sec.cpscu_base);
}

/// `ra8_err_t ra8_sram_set_security(uint32_t sa_mask)`.
pub fn ra8_sram_set_security(sa_mask: u32) u16 {
    sec.setSecurity(cpscu(), sa_mask) catch return val_err_invalid_arg;
    return val_ok;
}

/// `ra8_err_t ra8_sram_set_ecc_security(bool non_secure)`.
pub fn ra8_sram_set_ecc_security(non_secure: bool) u16 {
    sec.setEccSecurity(cpscu(), non_secure);
    return val_ok;
}

/// `ra8_err_t ra8_sram_set_boundary(uint8_t bank, uint32_t offset)`.
pub fn ra8_sram_set_boundary(bank: u8, offset: u32) u16 {
    sec.setBoundary(cpscu(), bank, offset) catch return val_err_invalid_arg;
    return val_ok;
}

/// `ra8_err_t ra8_sram_attach_handler(ra8_sram_error_fn_t fn, void* ctx)`.
pub fn ra8_sram_attach_handler(func: ?ErrFn, ctx: ?*anyopaque) u16 {
    const f = func orelse {
        ra8_log_emit_error(tag, "fn must not be nullptr");
        return val_err_null_ptr;
    };
    ra8_sram_on_error_slot.ptr().* = f;
    ra8_sram_on_error_ctx_slot.ptr().* = ctx;
    return val_ok;
}

/// `ra8_err_t ra8_sram_attach_bank_handler(uint8_t bank, ra8_sram_error_fn_t fn, void* ctx)`.
pub fn ra8_sram_attach_bank_handler(bank: u8, func: ?ErrFn, ctx: ?*anyopaque) u16 {
    const f = func orelse {
        ra8_log_emit_error(tag, "fn must not be nullptr");
        return val_err_null_ptr;
    };
    if (bank >= sec.bank_count) return val_err_invalid_arg;
    ra8_sram_on_error_bank_slot.ptr().*[bank] = f;
    ra8_sram_on_error_bank_ctx_slot.ptr().*[bank] = ctx;
    return val_ok;
}

/// `void ra8_sram_dispatch(uint8_t bank, bool is_2bit, uintptr_t err_addr)`:
/// the global handler first, then the bank's.
pub fn ra8_sram_dispatch(bank: u8, is_2bit: bool, err_addr: usize) void {
    if (bank >= sec.bank_count) return;
    const global_fn = ra8_sram_on_error_slot.ptr().*;
    const global_ctx = ra8_sram_on_error_ctx_slot.ptr().*;
    if (global_fn) |f| f(global_ctx, bank, is_2bit, err_addr);
    const bank_fn = ra8_sram_on_error_bank_slot.ptr().*[bank];
    const bank_ctx = ra8_sram_on_error_bank_ctx_slot.ptr().*[bank];
    if (bank_fn) |f| f(bank_ctx, bank, is_2bit, err_addr);
}

const Dispatcher = struct {
    pub fn fire(_: Dispatcher, bank: u8, is_2bit: bool, addr: usize) void {
        ra8_sram_dispatch(bank, is_2bit, addr);
    }
};

/// `uint16_t ra8_sram_dispatch_from_esr(ra8_sram_status_t* out_status)`.
pub fn ra8_sram_dispatch_from_esr(out_status: ?*sec.Status) u16 {
    var local: sec.Status = .{};
    if (ra8_sram_get_status(&local) != val_ok) return 0;
    if (out_status) |out| out.* = local;
    return sec.dispatchEsr(&local, Dispatcher{});
}
