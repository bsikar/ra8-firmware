//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for RSIP core, SHA-256, HMAC-SHA-256, and shared MMIO helpers
//! (`inc/ra8_rsip_core.h`, `ra8_rsip_internal.h`), replacing `ra8_rsip.c`.

const common = @import("abi_common.zig");
const rsip = @import("internal/rsip.zig");

const tag: [*:0]const u8 = "RSIP";

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

var s_state: rsip.State = .{};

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
    pub fn mstpEnable(_: Hw, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Hw, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn logInfo(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_info(tag, msg);
    }
    pub fn logErr(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn logErrVal(_: Hw, msg: [*:0]const u8, code: u16) void {
        common.ra8_log_emit_error_val(tag, msg, code);
    }
};

export fn priv_wait_bit(offset: u16, mask: u32) u16 {
    return rsip.waitBit(Hw{}, offset, mask);
}

export fn priv_hash_wait_done() u16 {
    return rsip.waitBit(Hw{}, rsip.off_hash_status, rsip.mask_isr_done);
}

export fn ra8_rsip_init(cfg: ?*const rsip.Config) u16 {
    return rsip.init(Hw{}, cfg);
}

export fn ra8_rsip_deinit() u16 {
    return rsip.deinit(Hw{}, &s_state);
}

export fn ra8_rsip_get_status(out: ?*u32) u16 {
    const p = out orelse {
        common.ra8_log_emit_error(tag, "out must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    p.* = Hw.read32(Hw{}, rsip.off_status);
    return common.k_ra8_ok;
}

export fn ra8_rsip_clear_status(mask: u32) u16 {
    return rsip.clearStatus(Hw{}, mask);
}

export fn ra8_rsip_attach_handler(fn_cb: ?rsip.EventFn, ctx: ?*anyopaque) u16 {
    s_state.fn_cb = fn_cb;
    s_state.ctx = ctx;
    return common.k_ra8_ok;
}

export fn ra8_rsip_dispatch() void {
    rsip.dispatch(Hw{}, &s_state);
}

export fn ra8_rsip_trng_read(buf: ?[*]u8, len: u32) u16 {
    return rsip.trngRead(Hw{}, buf, len);
}

export fn ra8_rsip_sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) u16 {
    return rsip.sha256OneShot(Hw{}, msg, msg_len, digest);
}

export fn ra8_rsip_sha256_init(ctx: ?*rsip.Sha256Ctx) u16 {
    return rsip.sha256Init(Hw{}, ctx);
}

export fn ra8_rsip_sha256_update(ctx: ?*rsip.Sha256Ctx, data: ?[*]const u8, len: u32) u16 {
    return rsip.sha256Update(Hw{}, ctx, data, len);
}

export fn ra8_rsip_sha256_final(ctx: ?*rsip.Sha256Ctx, digest_out: ?[*]u8) u16 {
    return rsip.sha256Final(Hw{}, ctx, digest_out);
}

export fn ra8_rsip_hmac_sha256_init(ctx: ?*rsip.HmacSha256Ctx, key: ?[*]const u8, key_len: u32) u16 {
    return rsip.hmacSha256Init(Hw{}, ctx, key, key_len);
}

export fn ra8_rsip_hmac_sha256_update(ctx: ?*rsip.HmacSha256Ctx, data: ?[*]const u8, len: u32) u16 {
    return rsip.hmacSha256Update(Hw{}, ctx, data, len);
}

export fn ra8_rsip_hmac_sha256_final(ctx: ?*rsip.HmacSha256Ctx, mac_out: ?[*]u8) u16 {
    return rsip.hmacSha256Final(Hw{}, ctx, mac_out);
}

export fn ra8_rsip_enter_stop() u16 {
    return rsip.enterStop(Hw{});
}

export fn ra8_rsip_exit_stop() u16 {
    return rsip.exitStop(Hw{});
}

export fn ra8_rsip_get_backend(op: u8) u8 {
    return rsip.getBackend(op);
}

export fn ra8_rsip_backend_name(backend: u8) [*:0]const u8 {
    return rsip.backendName(backend);
}
