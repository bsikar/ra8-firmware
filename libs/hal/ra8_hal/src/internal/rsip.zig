//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP core driver, shared MMIO/FIFO primitives, and FIPS 180-4 SHA-256 /
//! RFC 2104 HMAC-SHA-256 software backend. Replaces `ra8_rsip`.

const mmio_bus = @import("mmio_bus.zig");
pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_invalid_size: u16 = 0x105;
pub const err_not_supported: u16 = 0x107;
pub const err_hw_init_failed: u16 = 0x201;
pub const err_hw_timeout: u16 = 0x203;
pub const err_hw_error: u16 = 0x204;
pub const err_null_ptr: u16 = 0x504;

pub const base: usize = 0x403B_0000;
pub const mstp_rsip: u16 = (2 << 8) | 31;
pub const poll_budget: u32 = 4096;

pub const off_ctrl: u16 = 0x0000;
pub const off_status: u16 = 0x0004;
pub const off_isr: u16 = 0x000C;
pub const off_dotf0_ctrl: u16 = 0x0030;
pub const off_dotf1_ctrl: u16 = 0x0034;
pub const off_oem_bl_ver: u16 = 0x0050;
pub const off_oem_bl_inc: u16 = 0x0054;
pub const off_oem_bl_lock: u16 = 0x0058;
pub const off_kdf_ctrl: u16 = 0x0090;
pub const off_kdf_label: u16 = 0x0098;
pub const off_kdf_out: u16 = 0x009C;
pub const off_kdf_salt: u16 = 0x00A4;
pub const off_kdf_len: u16 = 0x00A8;
pub const off_kdf_ikm: u16 = 0x00AC;
pub const off_mbox_op: u16 = 0x0100;
pub const off_mbox_ret: u16 = 0x0140;
pub const off_data_in0: u16 = 0x1400;
pub const off_data_out0: u16 = 0x1410;
pub const off_key_stage: u16 = 0x1420;
pub const off_sym_ctrl: u16 = 0x1500;
pub const off_sym_keyh: u16 = 0x1508;
pub const off_sym_iv0: u16 = 0x150C;
pub const off_sym_aad_in: u16 = 0x151C;
pub const off_sym_tag: u16 = 0x1520;
pub const off_sym_aad_len: u16 = 0x1524;
pub const off_sym_pt_len: u16 = 0x1528;
pub const off_hash_ctrl: u16 = 0x1600;
pub const off_hash_status: u16 = 0x1604;
pub const off_hash_data_in: u16 = 0x1608;
pub const off_hash_digest: u16 = 0x1610;
pub const off_hash_hmac: u16 = 0x1660;
pub const off_asym_ctrl: u16 = 0x1700;
pub const off_asym_curve: u16 = 0x1708;
pub const off_asym_arg: u16 = 0x170C;
pub const off_asym_msg_in: u16 = 0x1714;
pub const off_asym_sig_in: u16 = 0x1718;
pub const off_asym_sig_out: u16 = 0x171C;
pub const off_asym_pub_x: u16 = 0x1720;
pub const off_asym_pub_y: u16 = 0x1724;
pub const off_asym_shared: u16 = 0x1728;
pub const off_asym_rsa_size: u16 = 0x172C;
pub const off_kv_ctrl: u16 = 0x1800;
pub const off_kv_slot: u16 = 0x1804;
pub const off_kv_data: u16 = 0x1808;
pub const off_kv_count: u16 = 0x180C;
pub const off_kw_ctrl: u16 = 0x1900;
pub const off_kw_kek: u16 = 0x1904;
pub const off_kw_iv0: u16 = 0x1908;
pub const off_kw_handle: u16 = 0x1918;
pub const off_kw_blob_in: u16 = 0x191C;
pub const off_kw_blob_out: u16 = 0x1920;
pub const off_oem_ctrl: u16 = 0x1A00;
pub const off_oem_arg: u16 = 0x1A04;
pub const off_oem_iv: u16 = 0x1A08;

pub const mask_ctrl_enable: u32 = 0x0000_0001;
pub const mask_ctrl_bist: u32 = 0x0000_0002;
pub const mask_ctrl_reset: u32 = 0x0000_0004;
const mask_status_bistok: u32 = 0x0000_0004;
pub const mask_isr_done: u32 = 0x0000_0001;
pub const mask_isr_asym_done: u32 = 0x0000_0008;
pub const mask_isr_kv_done: u32 = 0x0000_0010;
pub const mask_isr_kdf_done: u32 = 0x0000_0020;
pub const mask_isr_all: u32 = 0x0000_00FF;

pub const oem_cmd_invalid: u32 = 0;
pub const oem_cmd_aes128: u32 = 5;
pub const oem_cmd_aes192: u32 = 6;
pub const oem_cmd_aes256: u32 = 7;
pub const oem_cmd_rsa2048_priv: u32 = 13;
pub const oem_cmd_rsa3072_priv: u32 = 15;
pub const oem_cmd_rsa4096_priv: u32 = 17;
pub const oem_cmd_ecc_secp256r1_priv: u32 = 23;
pub const oem_cmd_ecc_secp384r1_priv: u32 = 25;
pub const oem_cmd_hmac_sha224: u32 = 26;
pub const oem_cmd_hmac_sha256: u32 = 27;
pub const oem_cmd_ecc_brain256r1_priv: u32 = 29;
pub const oem_cmd_ecc_brain384r1_priv: u32 = 31;
pub const oem_cmd_ecc_brain512r1_priv: u32 = 33;
pub const oem_cmd_ecc_secp256k1_priv: u32 = 35;
pub const oem_cmd_ecc_secp521r1_priv: u32 = 37;
pub const oem_cmd_ecc_ed25519_priv: u32 = 39;
pub const oem_cmd_hmac_sha384: u32 = 40;
pub const oem_cmd_hmac_sha512: u32 = 41;
pub const oem_cmd_hmac_sha512_224: u32 = 42;
pub const oem_cmd_hmac_sha512_256: u32 = 43;
pub const oem_cmd_chacha20: u32 = 48;

pub const handle_words_aes128: u32 = 8;
pub const handle_words_aes192: u32 = 12;
pub const handle_words_aes256: u32 = 12;
pub const handle_words_chacha20: u32 = 12;
pub const handle_words_hmac_sha224: u32 = 12;
pub const handle_words_hmac_sha256: u32 = 12;
pub const handle_words_hmac_sha384: u32 = 16;
pub const handle_words_hmac_sha512: u32 = 20;
pub const handle_words_ecc256_priv: u32 = 12;
pub const handle_words_ecc384_priv: u32 = 16;
pub const handle_words_ecc521_priv: u32 = 24;
pub const handle_words_rsa2048_priv: u32 = 132;
pub const handle_words_rsa3072_priv: u32 = 196;
pub const handle_words_rsa4096_priv: u32 = 260;

pub const Config = extern struct { run_bist: bool = false };
pub const EventFn = *const fn (ctx: ?*anyopaque, isr: u32) void;

pub const Handle = extern struct {
    alg: u32 = 0,
    body_words: u32 = 0,
    body: [260]u32 = @splat(0),
};

pub const Sha256Ctx = extern struct {
    state: [8]u32 = @splat(0),
    block: [64]u8 = @splat(0),
    total_bytes: u64 = 0,
    used: u32 = 0,
    initialized: u8 = 0,
};

pub const HmacSha256Ctx = extern struct {
    inner: Sha256Ctx = .{},
    key_block: [64]u8 = @splat(0),
    initialized: u8 = 0,
};

comptime {
    if (@sizeOf(Handle) != 1048) @compileError("Handle size mismatch");
    if (@sizeOf(Sha256Ctx) != 112 or @offsetOf(Sha256Ctx, "total_bytes") != 96)
        @compileError("Sha256Ctx layout mismatch");
    if (@sizeOf(HmacSha256Ctx) != 184) @compileError("HmacSha256Ctx size mismatch");
}

pub const State = struct {
    fn_cb: ?EventFn = null,
    ctx: ?*anyopaque = null,
};

pub fn packLe(p: [*]const u8) u32 {
    return @as(u32, p[0]) | (@as(u32, p[1]) << 8) | (@as(u32, p[2]) << 16) | (@as(u32, p[3]) << 24);
}

pub fn unpackLe(word: u32, p: [*]u8) void {
    p[0] = @truncate(word);
    p[1] = @truncate(word >> 8);
    p[2] = @truncate(word >> 16);
    p[3] = @truncate(word >> 24);
}

pub fn handleWordsFor(cmd: u32) u32 {
    return switch (cmd) {
        oem_cmd_aes128 => handle_words_aes128,
        oem_cmd_aes192 => handle_words_aes192,
        oem_cmd_aes256 => handle_words_aes256,
        oem_cmd_chacha20 => handle_words_chacha20,
        oem_cmd_hmac_sha224 => handle_words_hmac_sha224,
        oem_cmd_hmac_sha256 => handle_words_hmac_sha256,
        oem_cmd_hmac_sha384 => handle_words_hmac_sha384,
        oem_cmd_hmac_sha512, oem_cmd_hmac_sha512_224, oem_cmd_hmac_sha512_256 => handle_words_hmac_sha512,
        oem_cmd_ecc_secp256r1_priv, oem_cmd_ecc_secp256k1_priv, oem_cmd_ecc_brain256r1_priv, oem_cmd_ecc_ed25519_priv => handle_words_ecc256_priv,
        oem_cmd_ecc_secp384r1_priv, oem_cmd_ecc_brain384r1_priv, oem_cmd_ecc_brain512r1_priv => handle_words_ecc384_priv,
        oem_cmd_ecc_secp521r1_priv => handle_words_ecc521_priv,
        oem_cmd_rsa2048_priv => handle_words_rsa2048_priv,
        oem_cmd_rsa3072_priv => handle_words_rsa3072_priv,
        oem_cmd_rsa4096_priv => handle_words_rsa4096_priv,
        else => 0,
    };
}

pub fn aesAlgByte(alg: u32) u8 {
    return switch (alg) {
        oem_cmd_aes128 => 1,
        oem_cmd_aes192 => 2,
        oem_cmd_aes256 => 3,
        else => 0,
    };
}

pub fn waitBit(hw: anytype, offset: u16, mask: u32) u16 {
    var i: u32 = 0;
    while (i < poll_budget) : (i += 1) {
        const cond = (hw.read32(offset) & mask) == mask;
        if (hw.pollBit(offset, i, cond)) return ok;
    }
    return err_hw_timeout;
}

pub fn complete(hw: anytype, done_mask: u32) u16 {
    const w_err = waitBit(hw, off_isr, done_mask);
    if (w_err != ok) return w_err;
    const ret = hw.read32(off_mbox_ret);
    hw.write32(off_isr, done_mask);
    return if (ret != 0) err_hw_error else ok;
}

pub fn pushBytesToPort(hw: anytype, off: u16, in: [*]const u8, len: u32) void {
    var i: u32 = 0;
    while (len - i >= 4) : (i += 4) {
        hw.write32(off, packLe(in + i));
    }
    if (i < len) {
        var tail: u32 = 0;
        var b: u32 = 0;
        while (i + b < len) : (b += 1) {
            tail |= @as(u32, in[i + b]) << @intCast(b * 8);
        }
        hw.write32(off, tail);
    }
}

pub fn pushIvLanes(hw: anytype, base_off: u16, iv: [*]const u8, iv_len: u32) void {
    var w: u32 = 0;
    while (w < 4) : (w += 1) {
        const lane_base = w * 4;
        var lane: u32 = 0;
        var b: u32 = 0;
        while (b < 4) : (b += 1) {
            const idx = lane_base + b;
            if (idx < iv_len) lane |= @as(u32, iv[idx]) << @intCast(b * 8);
        }
        hw.write32(base_off + @as(u16, @intCast(w * 4)), lane);
    }
}

pub fn pushHandleBody(hw: anytype, handle: *const Handle) void {
    var w: u32 = 0;
    while (w < handle.body_words and w < 260) : (w += 1) {
        hw.write32(off_key_stage, handle.body[w]);
    }
}

pub fn loadHandle(hw: anytype, handle_opt: ?*const Handle) void {
    const handle = handle_opt orelse return;
    hw.write32(off_sym_keyh, handle.alg);
    pushHandleBody(hw, handle);
}

pub fn asymPush(hw: anytype, off: u16, buf: [*]const u8, len: u32) void {
    pushBytesToPort(hw, off, buf, len);
}

pub fn asymPull(hw: anytype, off: u16, buf: [*]u8, len: u32) void {
    var i: u32 = 0;
    while (len - i >= 4) : (i += 4) {
        unpackLe(hw.read32(off), buf + i);
    }
    if (i < len) {
        const word = hw.read32(off);
        var b: u32 = 0;
        while (i + b < len) : (b += 1) {
            buf[i + b] = @truncate(word >> @intCast(b * 8));
        }
    }
}

pub fn zeroHandleTail(handle: *Handle, words: u32) void {
    var w: u32 = words;
    while (w < 260) : (w += 1) handle.body[w] = 0;
}

fn runBist(hw: anytype) u16 {
    hw.write32(off_ctrl, hw.read32(off_ctrl) | mask_ctrl_bist);
    if (waitBit(hw, off_status, mask_status_bistok) != ok) return err_hw_init_failed;
    hw.write32(off_ctrl, hw.read32(off_ctrl) & ~mask_ctrl_bist);
    return ok;
}

pub fn init(hw: anytype, cfg_opt: ?*const Config) u16 {
    const cfg = cfg_opt orelse {
        hw.logErr("cfg must not be nullptr");
        return err_null_ptr;
    };
    const mst_err = hw.mstpEnable(mstp_rsip);
    if (mst_err != ok) {
        hw.logErrVal("rsip_init: mstp enable", mst_err);
        return mst_err;
    }
    hw.write32(off_ctrl, mask_ctrl_reset);
    hw.write32(off_ctrl, mask_ctrl_enable);
    if (cfg.run_bist) {
        const bist_err = runBist(hw);
        if (bist_err != ok) {
            _ = hw.mstpDisable(mstp_rsip);
            return bist_err;
        }
    }
    hw.write32(off_isr, mask_isr_all);
    hw.logInfo("rsip_init");
    return ok;
}

pub fn deinit(hw: anytype, s: *State) u16 {
    hw.write32(off_ctrl, 0);
    hw.write32(off_isr, mask_isr_all);
    s.fn_cb = null;
    s.ctx = null;
    return hw.mstpDisable(mstp_rsip);
}

pub fn clearStatus(hw: anytype, mask: u32) u16 {
    if ((mask & ~mask_isr_all) != 0 or mask == 0) return err_invalid_arg;
    hw.write32(off_isr, mask);
    return ok;
}

pub fn dispatch(hw: anytype, s: *const State) void {
    const snapshot = hw.read32(off_isr);
    if (snapshot == 0) return;
    hw.write32(off_isr, snapshot);
    if (s.fn_cb) |cb| cb(s.ctx, snapshot);
}

pub fn enterStop(hw: anytype) u16 {
    hw.write32(off_ctrl, 0);
    return hw.mstpDisable(mstp_rsip);
}

pub fn exitStop(hw: anytype) u16 {
    const mst_err = hw.mstpEnable(mstp_rsip);
    if (mst_err != ok) {
        hw.logErrVal("rsip_exit_stop: mstp enable", mst_err);
        return mst_err;
    }
    hw.write32(off_ctrl, mask_ctrl_enable);
    const bist_err = runBist(hw);
    if (bist_err != ok) {
        _ = hw.mstpDisable(mstp_rsip);
        return bist_err;
    }
    return ok;
}

/// Board/platform entropy provider hook wired into `ra8_rsip_trng_read`
/// (e.g., FSP RSIP-E50D TRNG procedure, co-processor TRNG, or secure element).
pub const TrngProviderFn = *const fn (buf: [*]u8, len: u32) u16;
var s_trng_provider: ?TrngProviderFn = null;

/// Install or clear the hardware TRNG provider backing `trngRead`.
pub fn setTrngProvider(provider: ?TrngProviderFn) void {
    @atomicStore(?TrngProviderFn, &s_trng_provider, provider, .release);
}

/// True when a TRNG provider callback is installed.
pub fn hasTrngProvider() bool {
    return @atomicLoad(?TrngProviderFn, &s_trng_provider, .acquire) != null;
}

pub fn trngRead(hw: anytype, buf_opt: ?[*]u8, len: u32) u16 {
    const buf = buf_opt orelse {
        hw.logErr("buf must not be nullptr");
        return err_null_ptr;
    };
    if (len == 0 or (len & 3) != 0) return err_invalid_arg;
    if (@atomicLoad(?TrngProviderFn, &s_trng_provider, .acquire)) |provider| {
        const rc = provider(buf, len);
        if (rc != ok) {
            std.crypto.secureZero(u8, buf[0..len]);
            return rc;
        }
        return ok;
    }
    std.crypto.secureZero(u8, buf[0..len]);
    return err_not_supported;
}

const sha256_k = [64]u32{
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
};
const sha256_h0 = [8]u32{
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
};

inline fn rotr(x: u32, comptime n: u5) u32 {
    return (x >> n) | (x << @intCast(@as(u6, 32) - n));
}

fn sha256Compress(st: *[8]u32, block: *const [64]u8) void {
    var w: [64]u32 = undefined;
    for (0..16) |i| {
        const b = i * 4;
        w[i] = (@as(u32, block[b]) << 24) | (@as(u32, block[b + 1]) << 16) | (@as(u32, block[b + 2]) << 8) | block[b + 3];
    }
    for (16..64) |i| {
        const b15 = w[i - 15];
        const b2 = w[i - 2];
        const s0 = rotr(b15, 7) ^ rotr(b15, 18) ^ (b15 >> 3);
        const s1 = rotr(b2, 17) ^ rotr(b2, 19) ^ (b2 >> 10);
        w[i] = w[i - 16] +% s0 +% w[i - 7] +% s1;
    }
    var a = st[0];
    var b = st[1];
    var c = st[2];
    var d = st[3];
    var e = st[4];
    var f = st[5];
    var g = st[6];
    var h = st[7];
    for (0..64) |i| {
        const s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        const ch = (e & f) ^ ((~e) & g);
        const temp1 = h +% s1 +% ch +% sha256_k[i] +% w[i];
        const s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        const maj = (a & b) ^ (a & c) ^ (b & c);
        const temp2 = s0 +% maj;
        h = g;
        g = f;
        f = e;
        e = d +% temp1;
        d = c;
        c = b;
        b = a;
        a = temp1 +% temp2;
    }
    st[0] +%= a;
    st[1] +%= b;
    st[2] +%= c;
    st[3] +%= d;
    st[4] +%= e;
    st[5] +%= f;
    st[6] +%= g;
    st[7] +%= h;
    std.crypto.secureZero(u32, &w);
}

pub fn sha256Init(hw: anytype, ctx_opt: ?*Sha256Ctx) u16 {
    const ctx = ctx_opt orelse {
        hw.logErr("ctx must not be nullptr");
        return err_null_ptr;
    };
    ctx.state = sha256_h0;
    ctx.used = 0;
    ctx.total_bytes = 0;
    ctx.initialized = 1;
    return ok;
}

pub fn sha256Update(hw: anytype, ctx_opt: ?*Sha256Ctx, data_opt: ?[*]const u8, len: u32) u16 {
    const ctx = ctx_opt orelse {
        hw.logErr("ctx must not be nullptr");
        return err_null_ptr;
    };
    if (data_opt == null and len != 0) return err_null_ptr;
    if (ctx.initialized != 1 or ctx.used >= 64) return err_invalid_state;
    if (len == 0) return ok;
    const max_bytes: u64 = 0xFFFF_FFFF_FFFF_FFFF / 8;
    if (ctx.total_bytes > max_bytes or @as(u64, len) > (max_bytes - ctx.total_bytes)) return err_invalid_size;
    const data = data_opt orelse return err_null_ptr;
    var consumed: u32 = 0;
    while (ctx.used != 0 and consumed < len) {
        ctx.block[ctx.used] = data[consumed];
        ctx.used += 1;
        consumed += 1;
        if (ctx.used == 64) {
            sha256Compress(&ctx.state, &ctx.block);
            ctx.used = 0;
        }
    }
    while (len - consumed >= 64) {
        sha256Compress(&ctx.state, @ptrCast(data + consumed));
        consumed += 64;
    }
    while (consumed < len) {
        ctx.block[ctx.used] = data[consumed];
        ctx.used += 1;
        consumed += 1;
    }
    ctx.total_bytes += len;
    return ok;
}

pub fn sha256Final(hw: anytype, ctx_opt: ?*Sha256Ctx, out_opt: ?[*]u8) u16 {
    const ctx = ctx_opt orelse {
        hw.logErr("ctx must not be nullptr");
        return err_null_ptr;
    };
    const out = out_opt orelse {
        hw.logErr("digest_out must not be nullptr");
        return err_null_ptr;
    };
    if (ctx.initialized != 1 or ctx.used >= 64) return err_invalid_state;
    const bit_len: u64 = ctx.total_bytes *% 8;
    ctx.block[ctx.used] = 0x80;
    ctx.used += 1;
    if (ctx.used > 56) {
        while (ctx.used < 64) : (ctx.used += 1) ctx.block[ctx.used] = 0;
        sha256Compress(&ctx.state, &ctx.block);
        ctx.used = 0;
    }
    while (ctx.used < 56) : (ctx.used += 1) ctx.block[ctx.used] = 0;
    for (0..8) |b| {
        const shift: u6 = @intCast((7 - b) * 8);
        ctx.block[56 + b] = @truncate(bit_len >> shift);
    }
    sha256Compress(&ctx.state, &ctx.block);
    for (0..8) |w| {
        const b = w * 4;
        out[b] = @truncate(ctx.state[w] >> 24);
        out[b + 1] = @truncate(ctx.state[w] >> 16);
        out[b + 2] = @truncate(ctx.state[w] >> 8);
        out[b + 3] = @truncate(ctx.state[w]);
    }
    std.crypto.secureZero(u32, &ctx.state);
    std.crypto.secureZero(u8, &ctx.block);
    ctx.total_bytes = 0;
    ctx.used = 0;
    ctx.initialized = 0;
    return ok;
}

pub fn sha256OneShot(hw: anytype, msg_opt: ?[*]const u8, msg_len: u32, digest_opt: ?[*]u8) u16 {
    const msg = msg_opt orelse {
        hw.logErr("msg must not be nullptr");
        return err_null_ptr;
    };
    const digest = digest_opt orelse {
        hw.logErr("digest must not be nullptr");
        return err_null_ptr;
    };
    var ctx: Sha256Ctx = undefined;
    const init_err = sha256Init(hw, &ctx);
    if (init_err != ok) return init_err;
    const upd_err = sha256Update(hw, &ctx, msg, msg_len);
    if (upd_err != ok) {
        std.crypto.secureZero(u32, &ctx.state);
        std.crypto.secureZero(u8, &ctx.block);
        return upd_err;
    }
    return sha256Final(hw, &ctx, digest);
}

pub fn hmacSha256Init(hw: anytype, ctx_opt: ?*HmacSha256Ctx, key_opt: ?[*]const u8, key_len: u32) u16 {
    const ctx = ctx_opt orelse {
        hw.logErr("ctx must not be nullptr");
        return err_null_ptr;
    };
    if (key_opt == null and key_len != 0) return err_null_ptr;
    ctx.key_block = @splat(0);
    if (key_len > 64) {
        const d_err = sha256OneShot(hw, key_opt, key_len, &ctx.key_block);
        if (d_err != ok) return d_err;
    } else if (key_len > 0) {
        const k = key_opt orelse return err_null_ptr;
        for (0..key_len) |i| ctx.key_block[i] = k[i];
    }
    const init_err = sha256Init(hw, &ctx.inner);
    if (init_err != ok) return init_err;
    var ipad: [64]u8 = undefined;
    defer std.crypto.secureZero(u8, &ipad);
    for (0..64) |i| ipad[i] = ctx.key_block[i] ^ 0x36;
    const upd_err = sha256Update(hw, &ctx.inner, &ipad, 64);
    if (upd_err != ok) {
        ctx.inner.initialized = 0;
        std.crypto.secureZero(u8, &ctx.key_block);
        return upd_err;
    }
    ctx.initialized = 1;
    return ok;
}

pub fn hmacSha256Update(hw: anytype, ctx_opt: ?*HmacSha256Ctx, data_opt: ?[*]const u8, len: u32) u16 {
    const ctx = ctx_opt orelse {
        hw.logErr("ctx must not be nullptr");
        return err_null_ptr;
    };
    if (ctx.initialized != 1) return err_invalid_state;
    return sha256Update(hw, &ctx.inner, data_opt, len);
}

pub fn hmacSha256Final(hw: anytype, ctx_opt: ?*HmacSha256Ctx, mac_opt: ?[*]u8) u16 {
    const ctx = ctx_opt orelse {
        hw.logErr("ctx must not be nullptr");
        return err_null_ptr;
    };
    const mac = mac_opt orelse {
        hw.logErr("mac_out must not be nullptr");
        return err_null_ptr;
    };
    if (ctx.initialized != 1) return err_invalid_state;
    var inner_digest: [32]u8 = @splat(0);
    defer std.crypto.secureZero(u8, &inner_digest);
    var res = sha256Final(hw, &ctx.inner, &inner_digest);
    if (res == ok) {
        var outer: [96]u8 = undefined;
        defer std.crypto.secureZero(u8, &outer);
        for (0..64) |i| outer[i] = ctx.key_block[i] ^ 0x5C;
        for (0..32) |i| outer[64 + i] = inner_digest[i];
        res = sha256OneShot(hw, &outer, 96, mac);
    }
    ctx.initialized = 0;
    std.crypto.secureZero(u8, &ctx.key_block);
    return res;
}

pub fn getBackend(op: u8) u8 {
    if (op == 1) return 1;
    if (op == 0 and hasTrngProvider()) return 2;
    return 0;
}

pub fn backendName(backend: u8) [:0]const u8 {
    return switch (backend) {
        1 => "software",
        2 => "hardware",
        else => "unsupported",
    };
}

const std = @import("std");
const rsip = @This();

const MockHw = struct {
    regs: [32]u32 = @splat(0),
    mstp_on: bool = false,

    pub fn read32(self: *MockHw, off: u16) u32 {
        if (off == rsip.off_status) return rsip.mask_status_bistok;
        return self.regs[off >> 2];
    }
    pub fn write32(self: *MockHw, off: u16, val: u32) void {
        if ((off >> 2) < 32) self.regs[off >> 2] = val;
    }
    pub fn pollBit(_: *MockHw, _: u16, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn mstpEnable(self: *MockHw, _: u16) u16 {
        self.mstp_on = true;
        return 0;
    }
    pub fn mstpDisable(self: *MockHw, _: u16) u16 {
        self.mstp_on = false;
        return 0;
    }
    pub const logInfo = mmio_bus.NoopOps.logInfo;
    pub fn logErr(_: *MockHw, _: [:0]const u8) void {}
    pub fn logErrVal(_: *MockHw, _: [:0]const u8, _: u16) void {}
};

test "init/deinit, trngRead fail-closed, SHA-256 and HMAC-SHA-256 KAT" {
    var hw = MockHw{};
    const cfg: rsip.Config = .{ .run_bist = true };
    try std.testing.expectEqual(@as(u16, 0), rsip.init(&hw, &cfg));
    try std.testing.expect(hw.mstp_on);

    var rnd: [16]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_not_supported, rsip.trngRead(&hw, &rnd, 16));
    try std.testing.expectEqual(rsip.err_invalid_arg, rsip.trngRead(&hw, &rnd, 3));

    var dig: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0), rsip.sha256OneShot(&hw, "abc", 3, &dig));
    try std.testing.expectEqual(@as(u8, 0xBA), dig[0]);
    try std.testing.expectEqual(@as(u8, 0xAD), dig[31]);

    var hctx: rsip.HmacSha256Ctx = undefined;
    var mac: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0), rsip.hmacSha256Init(&hw, &hctx, "Jefe", 4));
    try std.testing.expectEqual(@as(u16, 0), rsip.hmacSha256Update(&hw, &hctx, "what do ya want for nothing?", 28));
    try std.testing.expectEqual(@as(u16, 0), rsip.hmacSha256Final(&hw, &hctx, &mac));
    try std.testing.expectEqual(@as(u8, 0x5B), mac[0]);
    try std.testing.expectEqual(@as(u8, 0x43), mac[31]);
}

test "sha256 rejects corrupted used count and hmac scrubs key_block on final" {
    var hw = MockHw{};
    var ctx: rsip.Sha256Ctx = undefined;
    try std.testing.expectEqual(@as(u16, 0), rsip.sha256Init(&hw, &ctx));
    ctx.used = 64;
    var dig: [32]u8 = @splat(0);
    try std.testing.expectEqual(rsip.err_invalid_state, rsip.sha256Update(&hw, &ctx, "a", 1));
    try std.testing.expectEqual(rsip.err_invalid_state, rsip.sha256Final(&hw, &ctx, &dig));

    var hctx: rsip.HmacSha256Ctx = undefined;
    try std.testing.expectEqual(rsip.err_null_ptr, rsip.hmacSha256Init(&hw, &hctx, null, 4));
    try std.testing.expectEqual(@as(u16, 0), rsip.hmacSha256Init(&hw, &hctx, "secret", 6));
    var mac: [32]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0), rsip.hmacSha256Final(&hw, &hctx, &mac));
    for (hctx.key_block) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "trngRead delegates to installed TRNG provider and scrubs on failure" {
    const Provider = struct {
        fn okFill(buf: [*]u8, len: u32) u16 {
            for (0..len) |i| buf[i] = @truncate(0x30 + i);
            return rsip.ok;
        }
        fn failFill(buf: [*]u8, len: u32) u16 {
            for (0..len) |i| buf[i] = 0xFE;
            return rsip.err_hw_error;
        }
    };

    var hw = MockHw{};
    rsip.setTrngProvider(null);
    defer rsip.setTrngProvider(null);

    try std.testing.expect(!rsip.hasTrngProvider());
    try std.testing.expectEqual(@as(u8, 0), rsip.getBackend(0));

    var out: [16]u8 = @splat(0xAA);
    try std.testing.expectEqual(rsip.err_not_supported, rsip.trngRead(&hw, &out, out.len));
    for (out) |b| try std.testing.expectEqual(@as(u8, 0), b);

    rsip.setTrngProvider(Provider.okFill);
    try std.testing.expect(rsip.hasTrngProvider());
    try std.testing.expectEqual(@as(u8, 2), rsip.getBackend(0));
    try std.testing.expectEqual(rsip.ok, rsip.trngRead(&hw, &out, out.len));
    try std.testing.expectEqual(@as(u8, 0x30), out[0]);
    try std.testing.expectEqual(@as(u8, 0x3F), out[15]);

    rsip.setTrngProvider(Provider.failFill);
    try std.testing.expectEqual(rsip.err_hw_error, rsip.trngRead(&hw, &out, out.len));
    for (out) |b| try std.testing.expectEqual(@as(u8, 0), b);
}
