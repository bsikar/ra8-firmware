//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for RSIP asym/hash/KV/KW/KDF/DOTF (`ra8_rsip_asym.c` -> Zig).
//! Guarded behind `insecure_stub_crypto || off_target`.

const common = @import("abi_common.zig");
const options = @import("ra8_hal_options");
const rsip = @import("internal/rsip.zig");
const asym = @import("internal/rsip_asym.zig");

const tag: [*:0]const u8 = "RSIP";
const guarded = options.insecure_stub_crypto or options.off_target;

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
    pub fn logErr(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn internal_zero_handle_tail(handle: *rsip.Handle, words: u32) void {
    rsip.zeroHandleTail(handle, words);
}

export fn internal_asym_push(off: u16, buf: [*]const u8, len: u32) void {
    rsip.asymPush(Hw{}, off, buf, len);
}

export fn internal_asym_pull(off: u16, buf: [*]u8, len: u32) void {
    rsip.asymPull(Hw{}, off, buf, len);
}

export fn ra8_rsip_hash(alg: u32, msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8, digest_len: u32) u16 {
    return asym.hash(Hw{}, guarded, alg, msg, msg_len, digest, digest_len);
}

export fn ra8_rsip_hmac(key: ?*const rsip.Handle, msg: ?[*]const u8, msg_len: u32, mac: ?[*]u8, mac_len: u32) u16 {
    return asym.hmac(Hw{}, guarded, key, msg, msg_len, mac, mac_len);
}

export fn ra8_rsip_oem_bl_version_get(out: ?*u32) u16 {
    return asym.oemBlVerGet(Hw{}, guarded, out);
}

export fn ra8_rsip_oem_bl_version_increment() u16 {
    return asym.oemBlVerInc(Hw{}, guarded);
}

export fn ra8_rsip_oem_bl_version_lock() u16 {
    return asym.oemBlVerLock(Hw{}, guarded);
}

export fn ra8_rsip_kv_read(slot: u8, out: ?[*]u8) u16 {
    return asym.kvRead(Hw{}, guarded, slot, out);
}

export fn ra8_rsip_kv_write(slot: u8, in: ?[*]const u8) u16 {
    return asym.kvWrite(Hw{}, guarded, slot, in);
}

export fn ra8_rsip_kv_erase(slot: u8) u16 {
    return asym.kvErase(Hw{}, guarded, slot);
}

export fn ra8_rsip_kv_count(out: ?*u32) u16 {
    return asym.kvCount(Hw{}, guarded, out);
}

export fn ra8_rsip_key_wrap(kek: ?*const rsip.Handle, iv: ?[*]const u8, src: ?*const rsip.Handle, blob: ?[*]u8) u16 {
    return asym.keyWrap(Hw{}, guarded, kek, iv, src, blob);
}

export fn ra8_rsip_key_unwrap(kek: ?*const rsip.Handle, iv: ?[*]const u8, blob: ?[*]const u8, dest: ?*rsip.Handle) u16 {
    return asym.keyUnwrap(Hw{}, guarded, kek, iv, blob, dest);
}

export fn ra8_rsip_kdf(op: u32, ikm: ?*const rsip.Handle, label: ?[*]const u8, label_len: u32, salt: ?[*]const u8, salt_len: u32, out_len: u32, out: ?*rsip.Handle) u16 {
    return asym.kdf(Hw{}, guarded, op, ikm, label, label_len, salt, salt_len, out_len, out);
}

export fn ra8_rsip_dotf_route(which: u8, slot: u8, on: bool) u16 {
    return asym.dotfRoute(Hw{}, guarded, which, slot, on);
}
