//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for RSIP core, SHA-256, HMAC-SHA-256, and shared MMIO helpers
//! (`ra8_rsip_internal`).

const common = @import("hal_common.zig");
const rsip = @import("internal/rsip.zig");

const tag: [:0]const u8 = "RSIP";

pub const state_slot = common.SharedVar(rsip.State, "__ra8_hal_rsip_state", .{});

const Hw = struct {
    fn reg32(off: u16) *volatile u32 {
        return @ptrFromInt(rsip.base + @as(usize, off));
    }
    pub fn read32(_: Hw, off: u16) u32 {
        return reg32(off).*;
    }
    pub fn write32(_: Hw, off: u16, val: u32) void {
        reg32(off).* = val;
    }
    pub fn pollBit(_: Hw, off: u16, iter: u32, cond: bool) bool {
        return common.waitEval(reg32(off), iter, cond);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const logInfo = common.Log(tag).logInfo;
    pub fn logErr(_: Hw, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
    pub fn logErrVal(_: Hw, msg: [:0]const u8, code: u16) void {
        common.logErrorVal(tag, msg, code);
    }
};

pub fn ra8_rsip_init(cfg: ?*const rsip.Config) u16 {
    return rsip.init(Hw{}, cfg);
}

pub fn ra8_rsip_deinit() u16 {
    return rsip.deinit(Hw{}, &state_slot.ptr().*);
}

pub fn ra8_rsip_get_status(out: ?*u32) u16 {
    const p = out orelse {
        common.logError(tag, "out must not be nullptr");
        return common.err_null_ptr;
    };
    p.* = Hw.read32(Hw{}, rsip.off_status);
    return common.ok;
}

pub fn ra8_rsip_clear_status(mask: u32) u16 {
    return rsip.clearStatus(Hw{}, mask);
}

pub fn ra8_rsip_attach_handler(fn_cb: ?rsip.EventFn, ctx: ?*anyopaque) u16 {
    state_slot.ptr().*.fn_cb = fn_cb;
    state_slot.ptr().*.ctx = ctx;
    return common.ok;
}

pub fn ra8_rsip_dispatch() void {
    rsip.dispatch(Hw{}, &state_slot.ptr().*);
}

pub fn ra8_rsip_trng_read(buf: ?[*]u8, len: u32) u16 {
    return rsip.trngRead(Hw{}, buf, len);
}

pub fn ra8_rsip_sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) u16 {
    return rsip.sha256OneShot(Hw{}, msg, msg_len, digest);
}

pub fn ra8_rsip_sha256_init(ctx: ?*rsip.Sha256Ctx) u16 {
    return rsip.sha256Init(Hw{}, ctx);
}

pub fn ra8_rsip_sha256_update(ctx: ?*rsip.Sha256Ctx, data: ?[*]const u8, len: u32) u16 {
    return rsip.sha256Update(Hw{}, ctx, data, len);
}

pub fn ra8_rsip_sha256_final(ctx: ?*rsip.Sha256Ctx, digest_out: ?[*]u8) u16 {
    return rsip.sha256Final(Hw{}, ctx, digest_out);
}

pub fn ra8_rsip_hmac_sha256_init(ctx: ?*rsip.HmacSha256Ctx, key: ?[*]const u8, key_len: u32) u16 {
    return rsip.hmacSha256Init(Hw{}, ctx, key, key_len);
}

pub fn ra8_rsip_hmac_sha256_update(ctx: ?*rsip.HmacSha256Ctx, data: ?[*]const u8, len: u32) u16 {
    return rsip.hmacSha256Update(Hw{}, ctx, data, len);
}

pub fn ra8_rsip_hmac_sha256_final(ctx: ?*rsip.HmacSha256Ctx, mac_out: ?[*]u8) u16 {
    return rsip.hmacSha256Final(Hw{}, ctx, mac_out);
}

pub fn ra8_rsip_enter_stop() u16 {
    return rsip.enterStop(Hw{});
}

pub fn ra8_rsip_exit_stop() u16 {
    return rsip.exitStop(Hw{});
}

pub fn ra8_rsip_get_backend(op: u8) u8 {
    return rsip.getBackend(op);
}

pub fn ra8_rsip_backend_name(backend: u8) [*:0]const u8 {
    return rsip.backendName(backend).ptr;
}
