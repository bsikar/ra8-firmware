//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.3/v5.4 Security Manager Protocol (SMP) PDU codec,
//! LE Secure Connections (LESC) pairing state machine (Initiator & Responder,
//! Just Works, Numeric Comparison, Passkey Entry), IRK/CSRK key distribution,
//! and static BondStore re-exports. Zero heap allocation.

const std = @import("std");
const types = @import("types.zig");
const sc = @import("smp_crypto.zig");
const bond_store = @import("bond_store.zig");

const BleError = types.BleError;
const BdAddr = types.BdAddr;
const AddrType = types.AddrType;
const Role = types.Role;
const SecurityLevel = types.SecurityLevel;

pub const BondEntry = bond_store.BondEntry;
pub const BondStore = bond_store.BondStore;
pub const max_bonds = bond_store.max_bonds;

/// SMP Command Codes (Vol 3 Part H Section 3.3).
pub const Code = struct {
    pub const pairing_req: u8 = 0x01;
    pub const pairing_rsp: u8 = 0x02;
    pub const pairing_confirm: u8 = 0x03;
    pub const pairing_random: u8 = 0x04;
    pub const pairing_failed: u8 = 0x05;
    pub const encryption_info: u8 = 0x06;
    pub const central_id: u8 = 0x07;
    pub const identity_info: u8 = 0x08;
    pub const identity_addr_info: u8 = 0x09;
    pub const signing_info: u8 = 0x0A;
    pub const security_req: u8 = 0x0B;
    pub const pairing_public_key: u8 = 0x0C;
    pub const pairing_dhkey_check: u8 = 0x0D;
    pub const pairing_keypress_ntf: u8 = 0x0E;
};

/// SMP Key Distribution bitfield (Vol 3 Part H Section 3.6.1).
pub const KeyDist = struct {
    pub const enc_key: u8 = 0x01;
    pub const id_key: u8 = 0x02;
    pub const sign_key: u8 = 0x04;
    pub const link_key: u8 = 0x08;
};

/// SMP Pairing Failed Reason Codes (Vol 3 Part H Section 3.5.5).
pub const Reason = enum(u8) {
    passkey_entry_failed = 0x01,
    oob_not_available = 0x02,
    authentication_requirements = 0x03,
    confirm_value_failed = 0x04,
    pairing_not_supported = 0x05,
    encryption_key_size = 0x06,
    command_not_supported = 0x07,
    unspecified = 0x08,
    repeated_attempts = 0x09,
    invalid_parameters = 0x0A,
    dhkey_check_failed = 0x0B,
    numeric_comparison_failed = 0x0C,
    _,
};

/// IO Capability values (Vol 3 Part H Section 3.5.1).
pub const IoCap = enum(u8) {
    display_only = 0x00,
    display_yes_no = 0x01,
    keyboard_only = 0x02,
    no_input_no_output = 0x03,
    keyboard_display = 0x04,

    pub fn fromByte(b: u8) BleError!IoCap {
        return switch (b) {
            0x00 => .display_only,
            0x01 => .display_yes_no,
            0x02 => .keyboard_only,
            0x03 => .no_input_no_output,
            0x04 => .keyboard_display,
            else => error.InvalidParameter,
        };
    }
};

/// AuthReq bitfield (Vol 3 Part H Section 3.5.1).
pub const AuthReq = struct {
    pub const bonding: u8 = 0x01;
    pub const mitm: u8 = 0x04;
    pub const sc: u8 = 0x08;
    pub const keypress: u8 = 0x10;
    pub const ct2: u8 = 0x20;
};

pub const PairingFeatures = struct {
    io_cap: IoCap = .no_input_no_output,
    oob_flag: u8 = 0x00,
    auth_req: u8 = AuthReq.bonding | AuthReq.sc,
    max_enc_key_size: u8 = 16,
    init_key_dist: u8 = KeyDist.enc_key | KeyDist.id_key | KeyDist.sign_key,
    resp_key_dist: u8 = KeyDist.enc_key | KeyDist.id_key | KeyDist.sign_key,

    /// 3-byte big-endian IOcap vector for `f6`: `[AuthReq, OOB, IOCap]`.
    pub fn toF6IoCap(self: PairingFeatures) [3]u8 {
        return .{ self.auth_req, self.oob_flag, @backingInt(self.io_cap) };
    }
};

/// Decoded SMP PDU (wire values stored as received; multi-byte crypto fields
/// are LSB-first on wire).
pub const Pdu = union(enum) {
    pairing_req: PairingFeatures,
    pairing_rsp: PairingFeatures,
    pairing_confirm: [16]u8,
    pairing_random: [16]u8,
    pairing_failed: Reason,
    identity_info: [16]u8, // IRK (LSB-first)
    identity_addr_info: struct {
        addr_type: AddrType,
        addr: BdAddr,
    },
    signing_info: [16]u8, // CSRK (LSB-first)
    security_req: u8, // auth_req
    pairing_public_key: [64]u8,
    pairing_dhkey_check: [16]u8,
    pairing_keypress_ntf: u8,
};

pub fn decode(raw: []const u8) BleError!Pdu {
    if (raw.len == 0) return error.Truncated;
    const code = raw[0];
    const p = raw[1..];
    return switch (code) {
        Code.pairing_req, Code.pairing_rsp => blk: {
            if (p.len != 6) return error.InvalidLength;
            const io = try IoCap.fromByte(p[0]);
            if (p[1] > 1) return error.InvalidParameter;
            if (p[3] < 7 or p[3] > 16) return error.InvalidParameter;
            const feat = PairingFeatures{
                .io_cap = io,
                .oob_flag = p[1],
                .auth_req = p[2],
                .max_enc_key_size = p[3],
                .init_key_dist = p[4],
                .resp_key_dist = p[5],
            };
            break :blk if (code == Code.pairing_req) .{ .pairing_req = feat } else .{ .pairing_rsp = feat };
        },
        Code.pairing_confirm => blk: {
            if (p.len != 16) return error.InvalidLength;
            break :blk .{ .pairing_confirm = p[0..16].* };
        },
        Code.pairing_random => blk: {
            if (p.len != 16) return error.InvalidLength;
            break :blk .{ .pairing_random = p[0..16].* };
        },
        Code.pairing_failed => blk: {
            if (p.len != 1) return error.InvalidLength;
            break :blk .{ .pairing_failed = @fromBackingInt(@intCast(p[0])) };
        },
        Code.identity_info => blk: {
            if (p.len != 16) return error.InvalidLength;
            break :blk .{ .identity_info = p[0..16].* };
        },
        Code.identity_addr_info => blk: {
            if (p.len != 7) return error.InvalidLength;
            if (p[0] > 1) return error.InvalidParameter;
            break :blk .{ .identity_addr_info = .{
                .addr_type = if (p[0] == 0) .public else .random,
                .addr = .{ .bytes = p[1..7].* },
            } };
        },
        Code.signing_info => blk: {
            if (p.len != 16) return error.InvalidLength;
            break :blk .{ .signing_info = p[0..16].* };
        },
        Code.security_req => blk: {
            if (p.len != 1) return error.InvalidLength;
            break :blk .{ .security_req = p[0] };
        },
        Code.pairing_public_key => blk: {
            if (p.len != 64) return error.InvalidLength;
            break :blk .{ .pairing_public_key = p[0..64].* };
        },
        Code.pairing_dhkey_check => blk: {
            if (p.len != 16) return error.InvalidLength;
            break :blk .{ .pairing_dhkey_check = p[0..16].* };
        },
        Code.pairing_keypress_ntf => blk: {
            if (p.len != 1 or p[0] > 4) return error.InvalidParameter;
            break :blk .{ .pairing_keypress_ntf = p[0] };
        },
        else => error.InvalidOpcode,
    };
}

pub fn encode(out: []u8, pdu: Pdu) BleError![]const u8 {
    switch (pdu) {
        .pairing_req, .pairing_rsp => |f| {
            if (out.len < 7) return error.BufferTooSmall;
            out[0] = if (pdu == .pairing_req) Code.pairing_req else Code.pairing_rsp;
            out[1] = @backingInt(f.io_cap);
            out[2] = f.oob_flag;
            out[3] = f.auth_req;
            out[4] = f.max_enc_key_size;
            out[5] = f.init_key_dist;
            out[6] = f.resp_key_dist;
            return out[0..7];
        },
        .pairing_confirm => |v| {
            if (out.len < 17) return error.BufferTooSmall;
            out[0] = Code.pairing_confirm;
            @memcpy(out[1..17], &v);
            return out[0..17];
        },
        .pairing_random => |v| {
            if (out.len < 17) return error.BufferTooSmall;
            out[0] = Code.pairing_random;
            @memcpy(out[1..17], &v);
            return out[0..17];
        },
        .pairing_failed => |r| {
            if (out.len < 2) return error.BufferTooSmall;
            out[0] = Code.pairing_failed;
            out[1] = @backingInt(r);
            return out[0..2];
        },
        .identity_info => |irk| {
            if (out.len < 17) return error.BufferTooSmall;
            out[0] = Code.identity_info;
            @memcpy(out[1..17], &irk);
            return out[0..17];
        },
        .identity_addr_info => |id| {
            if (out.len < 8) return error.BufferTooSmall;
            out[0] = Code.identity_addr_info;
            out[1] = id.addr_type.smpAddrTypeBit();
            @memcpy(out[2..8], &id.addr.bytes);
            return out[0..8];
        },
        .signing_info => |csrk| {
            if (out.len < 17) return error.BufferTooSmall;
            out[0] = Code.signing_info;
            @memcpy(out[1..17], &csrk);
            return out[0..17];
        },
        .security_req => |ar| {
            if (out.len < 2) return error.BufferTooSmall;
            out[0] = Code.security_req;
            out[1] = ar;
            return out[0..2];
        },
        .pairing_public_key => |pk| {
            if (out.len < 65) return error.BufferTooSmall;
            out[0] = Code.pairing_public_key;
            @memcpy(out[1..65], &pk);
            return out[0..65];
        },
        .pairing_dhkey_check => |chk| {
            if (out.len < 17) return error.BufferTooSmall;
            out[0] = Code.pairing_dhkey_check;
            @memcpy(out[1..17], &chk);
            return out[0..17];
        },
        .pairing_keypress_ntf => |k| {
            if (out.len < 2) return error.BufferTooSmall;
            out[0] = Code.pairing_keypress_ntf;
            out[1] = k;
            return out[0..2];
        },
    }
}

/// Selected LESC association model (Core v5.4 Vol 3 Part H Table 2.8).
pub const PairingMethod = enum(u8) {
    just_works,
    numeric_comparison,
    passkey_entry,
};

pub fn selectLescMethod(init_f: PairingFeatures, resp_f: PairingFeatures) PairingMethod {
    const mitm_wanted = ((init_f.auth_req | resp_f.auth_req) & AuthReq.mitm) != 0;
    if (!mitm_wanted) return .just_works;
    return switch (init_f.io_cap) {
        .display_only => switch (resp_f.io_cap) {
            .keyboard_only, .keyboard_display => .passkey_entry,
            else => .just_works,
        },
        .display_yes_no => switch (resp_f.io_cap) {
            .display_yes_no, .keyboard_display => .numeric_comparison,
            .keyboard_only => .passkey_entry,
            else => .just_works,
        },
        .keyboard_only => switch (resp_f.io_cap) {
            .no_input_no_output => .just_works,
            else => .passkey_entry,
        },
        .no_input_no_output => .just_works,
        .keyboard_display => switch (resp_f.io_cap) {
            .display_only, .keyboard_only => .passkey_entry,
            .display_yes_no, .keyboard_display => .numeric_comparison,
            .no_input_no_output => .just_works,
        },
    };
}

/// LESC Pairing State Machine state.
pub const State = enum(u8) {
    idle = 0,
    // Initiator states
    init_wait_pairing_rsp,
    init_wait_pub_key,
    init_wait_confirm, // JW/NC: waiting for Cb; Passkey: waiting for Cbi
    init_wait_random, // JW/NC: waiting for Nb; Passkey: waiting for Nbi
    init_wait_user_confirm, // NC: waiting for local app confirm
    init_wait_dhkey_check,
    // Responder states
    resp_wait_pub_key,
    resp_wait_confirm, // Passkey: waiting for Cai
    resp_wait_random, // JW/NC: waiting for Na; Passkey: waiting for Nai
    resp_wait_user_confirm, // NC: waiting for local app confirm
    resp_wait_dhkey_check,
    // Complete (LTK ready for HCI encryption)
    complete,
    failed,
};

/// Side-effect event returned by SMP state machine step.
pub const Event = union(enum) {
    none,
    security_request: struct {
        conn_handle: u12,
        auth_req: u8,
    },
    numeric_comparison_request: struct {
        conn_handle: u12,
        passkey_6digit: u32,
    },
    pairing_complete: struct {
        conn_handle: u12,
        /// LTK in HCI wire order (LSB-first).
        ltk_le: [16]u8,
        security: SecurityLevel,
        /// True when local side is Initiator and should issue `LE_Start_Encryption`.
        start_encryption: bool,
    },
    keys_distributed: struct {
        conn_handle: u12,
        has_irk: bool,
        has_csrk: bool,
    },
    pairing_failed: struct {
        conn_handle: u12,
        reason: Reason,
    },
};

/// Output of one SMP step (0, 1, or 2 outgoing SMP PDUs + optional event).
pub const StepOutput = struct {
    pdu1: types.StaticBuf(65) = .{},
    pdu2: types.StaticBuf(65) = .{},
    event: Event = .none,

    fn setPdu1(self: *StepOutput, pdu: Pdu) BleError!void {
        const enc = try encode(&self.pdu1.data, pdu);
        self.pdu1.len = enc.len;
    }

    fn setPdu2(self: *StepOutput, pdu: Pdu) BleError!void {
        const enc = try encode(&self.pdu2.data, pdu);
        self.pdu2.len = enc.len;
    }
};

/// Single-connection LE Secure Connections SMP session.
pub const Session = struct {
    /// Minimum accepted encryption key size (16 bytes / 128-bit; blocks 7-byte KNOB).
    pub const min_enc_key_size: u8 = 16;

    state: State = .idle,
    conn_handle: u12 = 0,
    role: Role = .peripheral,
    method: PairingMethod = .just_works,

    local_features: PairingFeatures = .{},
    init_features: PairingFeatures = .{},
    resp_features: PairingFeatures = .{},

    /// 7-byte SMP addresses (addr_type_bit || BdAddr MSB-first).
    init_addr: [7]u8 = @splat(0),
    resp_addr: [7]u8 = @splat(0),
    peer_addr_type: AddrType = .public,
    peer_addr: BdAddr = BdAddr.zero,

    local_kp: sc.KeyPair = undefined,
    has_local_kp: bool = false,
    peer_pk: sc.PublicKey = undefined,
    dhkey: [32]u8 = @splat(0),

    // All crypto values kept in spec MSB-first order internally.
    na: [16]u8 = @splat(0),
    nb: [16]u8 = @splat(0),
    peer_confirm: [16]u8 = @splat(0),
    mac_key: [16]u8 = @splat(0),
    ltk_be: [16]u8 = @splat(0),

    // Passkey Entry (20 rounds) & Numeric Comparison state.
    passkey: u32 = 0,
    passkey_used: bool = false,
    failed_attempts: u8 = 0,
    passkey_round: u5 = 0,
    numeric_value: u32 = 0,
    pending_peer_dhkey_check: ?[16]u8 = null,

    /// Scrub ephemeral ECDH, nonce, MAC, and LTK secrets from session memory.
    pub fn zeroizeSecrets(self: *Session) void {
        if (self.has_local_kp) {
            self.local_kp.zeroize();
            self.has_local_kp = false;
        }
        std.crypto.secureZero(u8, &self.dhkey);
        std.crypto.secureZero(u8, &self.na);
        std.crypto.secureZero(u8, &self.nb);
        std.crypto.secureZero(u8, &self.peer_confirm);
        std.crypto.secureZero(u8, &self.mac_key);
        std.crypto.secureZero(u8, &self.ltk_be);
    }

    pub fn reset(self: *Session) void {
        const lf = self.local_features;
        const pk = self.passkey;
        const pk_used = self.passkey_used;
        const fails = self.failed_attempts;
        self.zeroizeSecrets();
        self.* = .{
            .local_features = lf,
            .passkey = pk,
            .passkey_used = pk_used,
            .failed_attempts = fails,
        };
    }

    /// Configure a fresh 6-digit passkey (`0..999_999`) for Passkey Entry pairing.
    pub fn setPasskey(self: *Session, passkey: u32) BleError!void {
        if (passkey > 999_999) return error.InvalidParameter;
        self.passkey = passkey;
        self.passkey_used = false;
    }

    /// Generate a fresh unbiased 6-digit passkey (`0..999_999`) from `rng`.
    pub fn regeneratePasskey(self: *Session, rng: types.Rng) u32 {
        // Rejection sampling on 20-bit draws avoids modulo bias over 0..999_999.
        while (true) {
            var buf: [4]u8 = undefined;
            rng.fill(&buf);
            const v = std.mem.readInt(u32, &buf, .little) & 0x000F_FFFF;
            if (v < 1_000_000) {
                self.passkey = v;
                self.passkey_used = false;
                return v;
            }
        }
    }

    /// Bluetooth Core Spec Vol 3 Part H Â§2.3.6 exponential backoff interval (ms).
    pub fn retryBackoffMs(self: *const Session) u32 {
        if (self.failed_attempts == 0) return 0;
        const shift: u5 = @intCast(@min(self.failed_attempts - 1, 10));
        return @as(u32, 1000) << shift;
    }

    pub fn isActive(self: *const Session) bool {
        return self.state != .idle and self.state != .complete and self.state != .failed;
    }

    fn raRbPasskey(self: *const Session) [16]u8 {
        var r: [16]u8 = @splat(0);
        if (self.method == .passkey_entry) {
            r[12] = @truncate(self.passkey >> 24);
            r[13] = @truncate(self.passkey >> 16);
            r[14] = @truncate(self.passkey >> 8);
            r[15] = @truncate(self.passkey);
        }
        return r;
    }

    fn passkeyZ(self: *const Session) u8 {
        const bit: u8 = @truncate((self.passkey >> self.passkey_round) & 1);
        return 0x80 | bit;
    }

    fn initPk(self: *const Session) sc.PublicKey {
        return if (self.role == .central) self.local_kp.public else self.peer_pk;
    }

    fn respPk(self: *const Session) sc.PublicKey {
        return if (self.role == .peripheral) self.local_kp.public else self.peer_pk;
    }

    fn securityLevel(self: *const Session) SecurityLevel {
        return switch (self.method) {
            .just_works => .encrypted,
            .numeric_comparison, .passkey_entry => .lesc_authenticated,
        };
    }

    fn fail(self: *Session, reason: Reason) BleError!StepOutput {
        const was_passkey = (self.method == .passkey_entry);
        self.zeroizeSecrets();
        if (was_passkey) {
            self.passkey = 0;
            self.passkey_used = true;
            self.failed_attempts +|= 1;
        }
        self.state = .failed;
        var out = StepOutput{};
        try out.setPdu1(.{ .pairing_failed = reason });
        out.event = .{ .pairing_failed = .{ .conn_handle = self.conn_handle, .reason = reason } };
        return out;
    }

    /// Initiator: start LESC pairing by emitting `Pairing Request`.
    pub fn startInitiator(
        self: *Session,
        conn_handle: u12,
        local_addr_type: AddrType,
        local_addr: BdAddr,
        peer_addr_type: AddrType,
        peer_addr: BdAddr,
    ) BleError!StepOutput {
        self.reset();
        self.conn_handle = conn_handle;
        self.role = .central;
        self.peer_addr_type = peer_addr_type;
        self.peer_addr = peer_addr;
        self.init_addr = local_addr.toSmpAddr(local_addr_type);
        self.resp_addr = peer_addr.toSmpAddr(peer_addr_type);
        self.init_features = self.local_features;
        self.init_features.auth_req |= AuthReq.sc;
        self.state = .init_wait_pairing_rsp;

        var out = StepOutput{};
        try out.setPdu1(.{ .pairing_req = self.init_features });
        return out;
    }

    /// Responder: emit `Security Request` to ask central to initiate pairing.
    pub fn buildSecurityRequest(self: *const Session, out_buf: []u8) BleError![]const u8 {
        return encode(out_buf, .{ .security_req = self.local_features.auth_req | AuthReq.sc });
    }

    /// Fail-closed wrapper for callers without link encryption state (rejects key-distribution PDUs).
    pub fn handlePdu(
        self: *Session,
        conn_handle: u12,
        role: Role,
        local_addr_type: AddrType,
        local_addr: BdAddr,
        peer_addr_type: AddrType,
        peer_addr: BdAddr,
        raw: []const u8,
        rng: types.Rng,
        bonds: *BondStore,
    ) BleError!StepOutput {
        return self.handlePduWithEnc(
            conn_handle,
            role,
            local_addr_type,
            local_addr,
            peer_addr_type,
            peer_addr,
            raw,
            rng,
            bonds,
            false,
        );
    }

    /// Process an inbound SMP PDU for `conn_handle` with explicit link encryption state.
    pub fn handlePduWithEnc(
        self: *Session,
        conn_handle: u12,
        role: Role,
        local_addr_type: AddrType,
        local_addr: BdAddr,
        peer_addr_type: AddrType,
        peer_addr: BdAddr,
        raw: []const u8,
        rng: types.Rng,
        bonds: *BondStore,
        link_encrypted: bool,
    ) BleError!StepOutput {
        const pdu = decode(raw) catch {
            var out = StepOutput{};
            try out.setPdu1(.{ .pairing_failed = .invalid_parameters });
            out.event = .{ .pairing_failed = .{ .conn_handle = conn_handle, .reason = .invalid_parameters } };
            if (!self.isActive() or self.conn_handle == conn_handle) {
                self.conn_handle = conn_handle;
                self.state = .failed;
            }
            return out;
        };

        // Post-encryption key distribution PDUs MUST only be accepted over an encrypted link.
        switch (pdu) {
            .identity_info => |irk_le| {
                if (!link_encrypted) return .{};
                if (bonds.setPeerIrk(peer_addr_type, peer_addr, irk_le)) {
                    const b = bonds.find(peer_addr_type, peer_addr).?;
                    return .{ .event = .{ .keys_distributed = .{
                        .conn_handle = conn_handle,
                        .has_irk = b.has_irk,
                        .has_csrk = b.has_csrk,
                    } } };
                }
                return .{};
            },
            .identity_addr_info => |id| {
                if (!link_encrypted) return .{};
                _ = bonds.setPeerIdentityAddr(peer_addr_type, peer_addr, id.addr_type, id.addr);
                return .{};
            },
            .signing_info => |csrk_le| {
                if (!link_encrypted) return .{};
                if (bonds.setPeerCsrk(peer_addr_type, peer_addr, csrk_le)) {
                    const b = bonds.find(peer_addr_type, peer_addr).?;
                    return .{ .event = .{ .keys_distributed = .{
                        .conn_handle = conn_handle,
                        .has_irk = b.has_irk,
                        .has_csrk = b.has_csrk,
                    } } };
                }
                return .{};
            },
            .security_req => |ar| {
                return .{ .event = .{ .security_request = .{
                    .conn_handle = conn_handle,
                    .auth_req = ar,
                } } };
            },
            else => {},
        }

        // Guard against another connection colliding with an in-progress pairing session.
        if (self.isActive() and self.conn_handle != conn_handle) {
            var out = StepOutput{};
            try out.setPdu1(.{ .pairing_failed = .repeated_attempts });
            out.event = .{ .pairing_failed = .{ .conn_handle = conn_handle, .reason = .repeated_attempts } };
            return out;
        }

        if (pdu == .pairing_failed) {
            if (self.method == .passkey_entry) {
                self.passkey = 0;
                self.passkey_used = true;
                self.failed_attempts +|= 1;
            }
            self.zeroizeSecrets();
            self.state = .failed;
            return .{ .event = .{ .pairing_failed = .{
                .conn_handle = conn_handle,
                .reason = pdu.pairing_failed,
            } } };
        }

        switch (pdu) {
            .pairing_req => |req| {
                if (role != .peripheral) return self.fail(.command_not_supported);
                if (self.isActive()) return self.fail(.repeated_attempts);
                if (req.oob_flag != 0) {
                    self.conn_handle = conn_handle;
                    return self.fail(.oob_not_available);
                }
                if ((req.auth_req & AuthReq.sc) == 0) {
                    self.conn_handle = conn_handle;
                    return self.fail(.authentication_requirements);
                }
                if (req.max_enc_key_size < min_enc_key_size or self.local_features.max_enc_key_size < min_enc_key_size) {
                    self.conn_handle = conn_handle;
                    return self.fail(.encryption_key_size);
                }
                self.reset();
                self.conn_handle = conn_handle;
                self.role = .peripheral;
                self.peer_addr_type = peer_addr_type;
                self.peer_addr = peer_addr;
                self.init_addr = peer_addr.toSmpAddr(peer_addr_type);
                self.resp_addr = local_addr.toSmpAddr(local_addr_type);
                self.init_features = req;
                self.resp_features = self.local_features;
                self.resp_features.auth_req |= AuthReq.sc;
                self.method = selectLescMethod(self.init_features, self.resp_features);
                // Block MITM downgrade to unauthenticated Just Works.
                if (((self.init_features.auth_req | self.resp_features.auth_req) & AuthReq.mitm) != 0 and
                    self.method == .just_works)
                {
                    return self.fail(.authentication_requirements);
                }
                // Block reuse of a stale/consumed passkey across retries (20-bit oracle defense).
                if (self.method == .passkey_entry and self.passkey_used) {
                    return self.fail(.repeated_attempts);
                }
                self.state = .resp_wait_pub_key;

                var out = StepOutput{};
                try out.setPdu1(.{ .pairing_rsp = self.resp_features });
                return out;
            },

            .pairing_rsp => |rsp| {
                if (self.state != .init_wait_pairing_rsp) return self.fail(.unspecified);
                if (rsp.oob_flag != 0) return self.fail(.oob_not_available);
                if ((rsp.auth_req & AuthReq.sc) == 0) return self.fail(.authentication_requirements);
                if (rsp.max_enc_key_size < min_enc_key_size or self.init_features.max_enc_key_size < min_enc_key_size) {
                    return self.fail(.encryption_key_size);
                }
                self.resp_features = rsp;
                self.method = selectLescMethod(self.init_features, self.resp_features);
                if (((self.init_features.auth_req | self.resp_features.auth_req) & AuthReq.mitm) != 0 and
                    self.method == .just_works)
                {
                    return self.fail(.authentication_requirements);
                }
                if (self.method == .passkey_entry and self.passkey_used) {
                    return self.fail(.repeated_attempts);
                }
                self.local_kp = try sc.KeyPair.generate(rng);
                self.has_local_kp = true;
                self.state = .init_wait_pub_key;

                var out = StepOutput{};
                try out.setPdu1(.{ .pairing_public_key = self.local_kp.public.toWire() });
                return out;
            },

            .pairing_public_key => |pk_wire| {
                const peer_pk = sc.PublicKey.fromWireStrict(&pk_wire) catch {
                    return self.fail(.invalid_parameters);
                };
                if (self.state == .resp_wait_pub_key) {
                    self.local_kp = try sc.KeyPair.generate(rng);
                    self.has_local_kp = true;
                    if (std.mem.eql(u8, &peer_pk.x, &self.local_kp.public.x)) {
                        return self.fail(.invalid_parameters);
                    }
                    self.peer_pk = peer_pk;
                    self.dhkey = self.local_kp.computeDhKey(peer_pk) catch {
                        return self.fail(.invalid_parameters);
                    };

                    var out = StepOutput{};
                    try out.setPdu1(.{ .pairing_public_key = self.local_kp.public.toWire() });
                    if (self.method == .passkey_entry) {
                        self.passkey_round = 0;
                        self.state = .resp_wait_confirm;
                    } else {
                        rng.fill(&self.nb);
                        const cb = sc.f4(self.local_kp.public.x, self.peer_pk.x, self.nb, 0x00);
                        try out.setPdu2(.{ .pairing_confirm = sc.reverseBytes(16, cb) });
                        self.state = .resp_wait_random;
                    }
                    return out;
                } else if (self.state == .init_wait_pub_key) {
                    if (std.mem.eql(u8, &peer_pk.x, &self.local_kp.public.x)) {
                        return self.fail(.invalid_parameters);
                    }
                    self.peer_pk = peer_pk;
                    self.dhkey = self.local_kp.computeDhKey(peer_pk) catch {
                        return self.fail(.invalid_parameters);
                    };
                    if (self.method == .passkey_entry) {
                        self.passkey_round = 0;
                        rng.fill(&self.na);
                        const ca = sc.f4(self.local_kp.public.x, self.peer_pk.x, self.na, self.passkeyZ());
                        self.state = .init_wait_confirm;
                        var out = StepOutput{};
                        try out.setPdu1(.{ .pairing_confirm = sc.reverseBytes(16, ca) });
                        return out;
                    } else {
                        self.state = .init_wait_confirm;
                        return .{};
                    }
                }
                return self.fail(.unspecified);
            },

            .pairing_confirm => |confirm_le| {
                const confirm_be = sc.reverseBytes(16, confirm_le);
                if (self.state == .init_wait_confirm) {
                    self.peer_confirm = confirm_be;
                    if (self.method != .passkey_entry) {
                        rng.fill(&self.na);
                    }
                    self.state = .init_wait_random;
                    var out = StepOutput{};
                    try out.setPdu1(.{ .pairing_random = sc.reverseBytes(16, self.na) });
                    return out;
                } else if (self.state == .resp_wait_confirm and self.method == .passkey_entry) {
                    self.peer_confirm = confirm_be;
                    rng.fill(&self.nb);
                    const cb = sc.f4(self.local_kp.public.x, self.peer_pk.x, self.nb, self.passkeyZ());
                    self.state = .resp_wait_random;
                    var out = StepOutput{};
                    try out.setPdu1(.{ .pairing_confirm = sc.reverseBytes(16, cb) });
                    return out;
                }
                return self.fail(.unspecified);
            },

            .pairing_random => |rand_le| {
                const rand_be = sc.reverseBytes(16, rand_le);
                if (self.state == .init_wait_random) {
                    self.nb = rand_be;
                    const z: u8 = if (self.method == .passkey_entry) self.passkeyZ() else 0x00;
                    const expected_cb = sc.f4(self.peer_pk.x, self.local_kp.public.x, self.nb, z);
                    if (!sc.eql16(expected_cb, self.peer_confirm)) {
                        return self.fail(.confirm_value_failed);
                    }
                    if (self.method == .passkey_entry and self.passkey_round < 19) {
                        self.passkey_round += 1;
                        rng.fill(&self.na);
                        const ca = sc.f4(self.local_kp.public.x, self.peer_pk.x, self.na, self.passkeyZ());
                        self.state = .init_wait_confirm;
                        var out = StepOutput{};
                        try out.setPdu1(.{ .pairing_confirm = sc.reverseBytes(16, ca) });
                        return out;
                    }
                    if (self.method == .numeric_comparison) {
                        self.numeric_value = sc.g2(self.initPk().x, self.respPk().x, self.na, self.nb) % 1_000_000;
                        self.state = .init_wait_user_confirm;
                        return .{ .event = .{ .numeric_comparison_request = .{
                            .conn_handle = self.conn_handle,
                            .passkey_6digit = self.numeric_value,
                        } } };
                    }
                    return self.initiatorSendDhKeyCheck();
                } else if (self.state == .resp_wait_random) {
                    self.na = rand_be;
                    if (self.method == .passkey_entry) {
                        const expected_ca = sc.f4(self.peer_pk.x, self.local_kp.public.x, self.na, self.passkeyZ());
                        if (!sc.eql16(expected_ca, self.peer_confirm)) {
                            return self.fail(.confirm_value_failed);
                        }
                        var out = StepOutput{};
                        try out.setPdu1(.{ .pairing_random = sc.reverseBytes(16, self.nb) });
                        if (self.passkey_round < 19) {
                            self.passkey_round += 1;
                            self.state = .resp_wait_confirm;
                        } else {
                            self.deriveKeys();
                            self.state = .resp_wait_dhkey_check;
                        }
                        return out;
                    } else {
                        var out = StepOutput{};
                        try out.setPdu1(.{ .pairing_random = sc.reverseBytes(16, self.nb) });
                        if (self.method == .numeric_comparison) {
                            self.numeric_value = sc.g2(self.initPk().x, self.respPk().x, self.na, self.nb) % 1_000_000;
                            self.state = .resp_wait_user_confirm;
                            out.event = .{ .numeric_comparison_request = .{
                                .conn_handle = self.conn_handle,
                                .passkey_6digit = self.numeric_value,
                            } };
                        } else {
                            self.deriveKeys();
                            self.state = .resp_wait_dhkey_check;
                        }
                        return out;
                    }
                }
                return self.fail(.unspecified);
            },

            .pairing_dhkey_check => |chk_le| {
                const chk_be = sc.reverseBytes(16, chk_le);
                if (self.state == .resp_wait_user_confirm) {
                    self.pending_peer_dhkey_check = chk_be;
                    return .{};
                } else if (self.state == .resp_wait_dhkey_check) {
                    return self.responderVerifyEaAndFinish(chk_be, bonds);
                } else if (self.state == .init_wait_dhkey_check) {
                    const rb = self.raRbPasskey();
                    const expected_eb = sc.f6(
                        self.mac_key,
                        self.nb,
                        self.na,
                        rb,
                        self.resp_features.toF6IoCap(),
                        self.resp_addr,
                        self.init_addr,
                    );
                    if (!sc.eql16(expected_eb, chk_be)) {
                        return self.fail(.dhkey_check_failed);
                    }
                    const ltk_le = sc.reverseBytes(16, self.ltk_be);
                    const sec = self.securityLevel();
                    if ((self.init_features.auth_req & self.resp_features.auth_req & AuthReq.bonding) != 0) {
                        if (!bonds.upsert(self.peer_addr_type, self.peer_addr, ltk_le, sec)) {
                            return self.fail(.authentication_requirements);
                        }
                    }
                    if (self.method == .passkey_entry) {
                        self.passkey = 0;
                        self.passkey_used = true;
                        self.failed_attempts = 0;
                    }
                    self.zeroizeSecrets();
                    self.state = .complete;
                    return .{ .event = .{ .pairing_complete = .{
                        .conn_handle = self.conn_handle,
                        .ltk_le = ltk_le,
                        .security = sec,
                        .start_encryption = true,
                    } } };
                }
                return self.fail(.unspecified);
            },

            .pairing_keypress_ntf => return .{},
            .identity_info, .identity_addr_info, .signing_info, .security_req, .pairing_failed => unreachable,
        }
    }

    /// Application callback confirming or rejecting Numeric Comparison value.
    pub fn confirmNumericComparison(self: *Session, accepted: bool, bonds: *BondStore) BleError!StepOutput {
        if (self.state != .init_wait_user_confirm and self.state != .resp_wait_user_confirm) {
            return error.InvalidState;
        }
        if (!accepted) {
            return self.fail(.numeric_comparison_failed);
        }
        if (self.state == .init_wait_user_confirm) {
            return self.initiatorSendDhKeyCheck();
        }
        self.deriveKeys();
        self.state = .resp_wait_dhkey_check;
        if (self.pending_peer_dhkey_check) |ea| {
            self.pending_peer_dhkey_check = null;
            return self.responderVerifyEaAndFinish(ea, bonds);
        }
        return .{};
    }

    fn deriveKeys(self: *Session) void {
        const res = sc.f5(self.dhkey, self.na, self.nb, self.init_addr, self.resp_addr);
        self.mac_key = res.mac_key;
        self.ltk_be = res.ltk;
    }

    fn initiatorSendDhKeyCheck(self: *Session) BleError!StepOutput {
        self.deriveKeys();
        const r = self.raRbPasskey();
        const ea = sc.f6(
            self.mac_key,
            self.na,
            self.nb,
            r,
            self.init_features.toF6IoCap(),
            self.init_addr,
            self.resp_addr,
        );
        self.state = .init_wait_dhkey_check;
        var out = StepOutput{};
        try out.setPdu1(.{ .pairing_dhkey_check = sc.reverseBytes(16, ea) });
        return out;
    }

    fn responderVerifyEaAndFinish(self: *Session, ea_be: [16]u8, bonds: *BondStore) BleError!StepOutput {
        const r = self.raRbPasskey();
        const expected_ea = sc.f6(
            self.mac_key,
            self.na,
            self.nb,
            r,
            self.init_features.toF6IoCap(),
            self.init_addr,
            self.resp_addr,
        );
        if (!sc.eql16(expected_ea, ea_be)) {
            return self.fail(.dhkey_check_failed);
        }
        const eb = sc.f6(
            self.mac_key,
            self.nb,
            self.na,
            r,
            self.resp_features.toF6IoCap(),
            self.resp_addr,
            self.init_addr,
        );
        const ltk_le = sc.reverseBytes(16, self.ltk_be);
        const sec = self.securityLevel();
        if ((self.init_features.auth_req & self.resp_features.auth_req & AuthReq.bonding) != 0) {
            if (!bonds.upsert(self.peer_addr_type, self.peer_addr, ltk_le, sec)) {
                return self.fail(.authentication_requirements);
            }
        }
        if (self.method == .passkey_entry) {
            self.passkey = 0;
            self.passkey_used = true;
            self.failed_attempts = 0;
        }
        self.zeroizeSecrets();
        self.state = .complete;
        var out = StepOutput{};
        try out.setPdu1(.{ .pairing_dhkey_check = sc.reverseBytes(16, eb) });
        out.event = .{ .pairing_complete = .{
            .conn_handle = self.conn_handle,
            .ltk_le = ltk_le,
            .security = sec,
            .start_encryption = false,
        } };
        return out;
    }
};

const testing = std.testing;
const sim = @import("sim.zig");

fn hex(comptime N: usize, comptime s: []const u8) [N]u8 {
    return comptime blk: {
        var out: [N]u8 = undefined;
        var i: usize = 0;
        var j: usize = 0;
        while (i < s.len) : (i += 1) {
            const ch = s[i];
            if (ch == ' ' or ch == '_' or ch == '\n') continue;
            const hi = hexNib(ch);
            i += 1;
            const lo = hexNib(s[i]);
            out[j] = (hi << 4) | lo;
            j += 1;
        }
        if (j != N) @compileError("hex length mismatch");
        break :blk out;
    };
}

fn hexNib(comptime c: u8) u8 {
    return switch (c) {
        '0'...'9' => c - '0',
        'a'...'f' => c - 'a' + 10,
        'A'...'F' => c - 'A' + 10,
        else => @compileError("invalid hex digit"),
    };
}

test "RFC 4493 / Core Spec Appendix D.1 AES-CMAC test vectors" {
    const key = hex(16, "2b7e1516 28aed2a6 abf71588 09cf4f3c");
    const mac0 = sc.aesCmac(key, &.{});
    try testing.expectEqualSlices(u8, &hex(16, "bb1d6929 e9593728 7fa37d12 9b756746"), &mac0);
    const msg16 = hex(16, "6bc1bee2 2e409f96 e93d7e11 7393172a");
    const mac16 = sc.aesCmac(key, &msg16);
    try testing.expectEqualSlices(u8, &hex(16, "070a16b4 6b4d4144 f79bdd9d d04a287c"), &mac16);
    const msg40 = hex(40, "6bc1bee2 2e409f96 e93d7e11 7393172a ae2d8a57 1e03ac9c 9eb76fac 45af8e51 30c81c46 a35ce411");
    const mac40 = sc.aesCmac(key, &msg40);
    try testing.expectEqualSlices(u8, &hex(16, "dfa66747 de9ae630 30ca3261 1497c827"), &mac40);
}

test "Core Spec LE Secure Connections P-256 Debug Keypair & ECDH symmetry" {
    const dbg_sk = hex(32, "3f49f6d4 a3c55f38 74c9b3e3 d2103f50 4aff607b eb40b799 5899b8a6 cd3c1abd");
    const dbg_pkx = hex(32, "20b003d2 f297be2c 5e2c83a7 e9f9a5b9 eff49111 acf4fddb cc030148 0e359de6");
    const dbg_pky = hex(32, "dc809c49 652aeb6d 63329abf 5a52155c 766345c2 8fed3024 741c8ed0 1589d28b");

    const kp_a = try sc.KeyPair.fromSecret(dbg_sk);
    try testing.expectEqualSlices(u8, &dbg_pkx, &kp_a.public.x);
    try testing.expectEqualSlices(u8, &dbg_pky, &kp_a.public.y);

    const wire = kp_a.public.toWire();
    const parsed = try sc.PublicKey.fromWire(&wire);
    try testing.expectEqualSlices(u8, &dbg_pkx, &parsed.x);
    try testing.expectEqualSlices(u8, &dbg_pky, &parsed.y);

    var bad_wire = wire;
    bad_wire[0] ^= 0x01;
    try testing.expectError(error.InvalidPublicKey, sc.PublicKey.fromWire(&bad_wire));

    const zero_wire: [64]u8 = @splat(0);
    try testing.expectError(error.InvalidPublicKey, sc.PublicKey.fromWire(&zero_wire));

    var drng = sim.DeterministicRng.init(0x1634_BEEF);
    const kp_b = try sc.KeyPair.generate(drng.rng());
    const dh_ab = try kp_a.computeDhKey(kp_b.public);
    const dh_ba = try kp_b.computeDhKey(kp_a.public);
    try testing.expectEqualSlices(u8, &dh_ab, &dh_ba);
}

test "LESC crypto toolbox f4/f5/f6/g2/h6/h7 determinism & domain separation" {
    const dbg_sk = hex(32, "3f49f6d4 a3c55f38 74c9b3e3 d2103f50 4aff607b eb40b799 5899b8a6 cd3c1abd");
    const kp_a = try sc.KeyPair.fromSecret(dbg_sk);
    var drng = sim.DeterministicRng.init(0xCAFE_1234);
    const kp_b = try sc.KeyPair.generate(drng.rng());
    const dh = try kp_a.computeDhKey(kp_b.public);

    var na: [16]u8 = undefined;
    var nb: [16]u8 = undefined;
    drng.rng().fill(&na);
    drng.rng().fill(&nb);

    const a1 = (types.BdAddr{ .bytes = .{ 0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C } }).toSmpAddr(.public);
    const a2 = (types.BdAddr{ .bytes = .{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC } }).toSmpAddr(.public);

    const c0 = sc.f4(kp_a.public.x, kp_b.public.x, na, 0x00);
    const c1 = sc.f4(kp_a.public.x, kp_b.public.x, na, 0x81);
    try testing.expect(!sc.eql16(c0, c1));

    const keys = sc.f5(dh, na, nb, a1, a2);
    try testing.expect(!sc.eql16(keys.mac_key, keys.ltk));
    const check_a = sc.f6(keys.mac_key, na, nb, @splat(0), .{ 0x09, 0, 3 }, a1, a2);
    const check_b = sc.f6(keys.mac_key, nb, na, @splat(0), .{ 0x09, 0, 3 }, a2, a1);
    try testing.expect(!sc.eql16(check_a, check_b));
    const num = sc.g2(kp_a.public.x, kp_b.public.x, na, nb);
    try testing.expectEqual(num, sc.g2(kp_a.public.x, kp_b.public.x, na, nb));
    const k6 = sc.h6(keys.ltk, .{ 't', 'm', 'p', '1' });
    const k7 = sc.h7(@splat(0), keys.ltk);
    try testing.expect(!sc.eql16(k6, k7));
}

fn runPairingExchange(
    init_feat: PairingFeatures,
    resp_feat: PairingFeatures,
    passkey_init: u32,
    passkey_resp: u32,
    accept_nc: bool,
) !struct {
    init_state: State,
    resp_state: State,
    init_ltk: ?[16]u8,
    resp_ltk: ?[16]u8,
    init_nc: ?u32,
    resp_nc: ?u32,
} {
    var init_s = Session{ .local_features = init_feat };
    var resp_s = Session{ .local_features = resp_feat };
    var init_bonds = BondStore{};
    var resp_bonds = BondStore{};
    var rng_i = sim.DeterministicRng.init(0x1111_2222);
    var rng_r = sim.DeterministicRng.init(0x3333_4444);

    const addr_i = types.BdAddr{ .bytes = .{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 } };
    const addr_r = types.BdAddr{ .bytes = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF } };

    var q_to_r = types.FixedQueue(types.StaticBuf(65), 8){};
    var q_to_i = types.FixedQueue(types.StaticBuf(65), 8){};

    try init_s.setPasskey(passkey_init);
    try resp_s.setPasskey(passkey_resp);
    const start = try init_s.startInitiator(1, .public, addr_i, .public, addr_r);
    if (start.pdu1.len > 0) try q_to_r.push(start.pdu1);

    var init_ltk: ?[16]u8 = null;
    var resp_ltk: ?[16]u8 = null;
    var init_nc: ?u32 = null;
    var resp_nc: ?u32 = null;

    var guard: usize = 0;
    while (guard < 200) : (guard += 1) {
        var moved = false;
        if (q_to_r.pop()) |pkt| {
            moved = true;
            const st = try resp_s.handlePdu(1, .peripheral, .public, addr_r, .public, addr_i, pkt.slice(), rng_r.rng(), &resp_bonds);
            if (st.pdu1.len > 0) try q_to_i.push(st.pdu1);
            if (st.pdu2.len > 0) try q_to_i.push(st.pdu2);
            switch (st.event) {
                .numeric_comparison_request => |nc| {
                    resp_nc = nc.passkey_6digit;
                    const c = try resp_s.confirmNumericComparison(accept_nc, &resp_bonds);
                    if (c.pdu1.len > 0) try q_to_i.push(c.pdu1);
                    if (c.event == .pairing_complete) resp_ltk = c.event.pairing_complete.ltk_le;
                },
                .pairing_complete => |pc| resp_ltk = pc.ltk_le,
                else => {},
            }
        }
        if (q_to_i.pop()) |pkt| {
            moved = true;
            const st = try init_s.handlePdu(1, .central, .public, addr_i, .public, addr_r, pkt.slice(), rng_i.rng(), &init_bonds);
            if (st.pdu1.len > 0) try q_to_r.push(st.pdu1);
            if (st.pdu2.len > 0) try q_to_r.push(st.pdu2);
            switch (st.event) {
                .numeric_comparison_request => |nc| {
                    init_nc = nc.passkey_6digit;
                    const c = try init_s.confirmNumericComparison(accept_nc, &init_bonds);
                    if (c.pdu1.len > 0) try q_to_r.push(c.pdu1);
                },
                .pairing_complete => |pc| init_ltk = pc.ltk_le,
                else => {},
            }
        }
        if (!moved) break;
    }

    return .{
        .init_state = init_s.state,
        .resp_state = resp_s.state,
        .init_ltk = init_ltk,
        .resp_ltk = resp_ltk,
        .init_nc = init_nc,
        .resp_nc = resp_nc,
    };
}

test "SMP LESC Just Works full pairing derives matching LTK" {
    const res = try runPairingExchange(
        .{ .io_cap = .no_input_no_output, .auth_req = AuthReq.bonding | AuthReq.sc },
        .{ .io_cap = .no_input_no_output, .auth_req = AuthReq.bonding | AuthReq.sc },
        0,
        0,
        true,
    );
    try testing.expectEqual(State.complete, res.init_state);
    try testing.expectEqual(State.complete, res.resp_state);
    try testing.expectEqualSlices(u8, &res.init_ltk.?, &res.resp_ltk.?);
}

test "SMP LESC Numeric Comparison displays identical 6-digit value & handles user rejection" {
    const feat = PairingFeatures{
        .io_cap = .display_yes_no,
        .auth_req = AuthReq.bonding | AuthReq.sc | AuthReq.mitm,
    };
    const ok = try runPairingExchange(feat, feat, 0, 0, true);
    try testing.expectEqual(State.complete, ok.init_state);
    try testing.expectEqual(State.complete, ok.resp_state);
    try testing.expectEqual(ok.init_nc.?, ok.resp_nc.?);
    try testing.expectEqualSlices(u8, &ok.init_ltk.?, &ok.resp_ltk.?);

    const rej = try runPairingExchange(feat, feat, 0, 0, false);
    try testing.expectEqual(State.failed, rej.init_state);
    try testing.expectEqual(State.failed, rej.resp_state);
    try testing.expectEqual(@as(?[16]u8, null), rej.init_ltk);
}

test "SMP LESC Passkey Entry (20 rounds) succeeds on matching passkey and fails on mismatch" {
    const init_f = PairingFeatures{
        .io_cap = .keyboard_only,
        .auth_req = AuthReq.bonding | AuthReq.sc | AuthReq.mitm,
    };
    const resp_f = PairingFeatures{
        .io_cap = .display_only,
        .auth_req = AuthReq.bonding | AuthReq.sc | AuthReq.mitm,
    };

    const ok = try runPairingExchange(init_f, resp_f, 482917, 482917, true);
    try testing.expectEqual(State.complete, ok.init_state);
    try testing.expectEqual(State.complete, ok.resp_state);
    try testing.expectEqualSlices(u8, &ok.init_ltk.?, &ok.resp_ltk.?);

    const bad = try runPairingExchange(init_f, resp_f, 482917, 482916, true);
    try testing.expectEqual(State.failed, bad.init_state);
    try testing.expectEqual(State.failed, bad.resp_state);
    try testing.expectEqual(@as(?[16]u8, null), bad.init_ltk);
}

test "SMP key distribution PDUs (IRK, IdentityAddr, CSRK) and Security Request" {
    var bonds = BondStore{};
    var sess = Session{};
    var rng = sim.DeterministicRng.init(0xABCD);
    const local_a = BdAddr{ .bytes = .{ 1, 2, 3, 4, 5, 6 } };
    const peer_a = BdAddr{ .bytes = .{ 9, 8, 7, 6, 5, 4 } };
    bonds.put(.public, peer_a, @splat(0x42), .lesc_authenticated);

    var buf: [32]u8 = undefined;
    const sec_req = try encode(&buf, .{ .security_req = AuthReq.bonding | AuthReq.sc | AuthReq.mitm });
    const sr_out = try sess.handlePdu(2, .central, .public, local_a, .public, peer_a, sec_req, rng.rng(), &bonds);
    try testing.expectEqual(@as(u8, AuthReq.bonding | AuthReq.sc | AuthReq.mitm), sr_out.event.security_request.auth_req);

    const irk = [16]u8{ 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F };
    const id_pdu = try encode(&buf, .{ .identity_info = irk });
    const id_out = try sess.handlePduWithEnc(2, .central, .public, local_a, .public, peer_a, id_pdu, rng.rng(), &bonds, true);
    try testing.expect(id_out.event.keys_distributed.has_irk);

    const csrk = [16]u8{ 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F };
    const sign_pdu = try encode(&buf, .{ .signing_info = csrk });
    const sign_out = try sess.handlePduWithEnc(2, .central, .public, local_a, .public, peer_a, sign_pdu, rng.rng(), &bonds, true);
    try testing.expect(sign_out.event.keys_distributed.has_csrk);

    const entry = bonds.find(.public, peer_a).?;
    try testing.expectEqualSlices(u8, &irk, &entry.irk_le);
    try testing.expectEqualSlices(u8, &csrk, &entry.csrk_le);
}

test "SMP blocks MITM downgrade to Just Works, 7-byte KNOB key, debug key, passkey reuse, and zeroizes secrets" {
    var prng = sim.DeterministicRng.init(0xA1B2_C3D4);
    const rng = prng.rng();
    const local_addr = BdAddr{ .bytes = .{ 1, 2, 3, 4, 5, 6 } };
    const peer_addr = BdAddr{ .bytes = .{ 6, 5, 4, 3, 2, 1 } };
    var bonds = BondStore{};

    // 1. MITM downgrade to Just Works (local requires MITM, peer claims no_input_no_output).
    {
        var resp = Session{
            .local_features = .{
                .io_cap = .display_yes_no,
                .auth_req = AuthReq.bonding | AuthReq.sc | AuthReq.mitm,
            },
        };
        var pdu_buf: [16]u8 = undefined;
        const req_raw = try encode(&pdu_buf, .{
            .pairing_req = .{
                .io_cap = .no_input_no_output,
                .auth_req = AuthReq.bonding | AuthReq.sc, // cleared MITM
                .max_enc_key_size = 16,
            },
        });
        const step = try resp.handlePdu(1, .peripheral, .public, local_addr, .public, peer_addr, req_raw, rng, &bonds);
        try testing.expectEqual(State.failed, resp.state);
        try testing.expectEqual(Reason.authentication_requirements, step.event.pairing_failed.reason);
    }

    // 2. 7-byte KNOB encryption key size rejected with encryption_key_size.
    {
        var resp = Session{ .local_features = .{ .io_cap = .no_input_no_output, .auth_req = AuthReq.bonding | AuthReq.sc } };
        var pdu_buf: [16]u8 = undefined;
        const req_raw = try encode(&pdu_buf, .{ .pairing_req = .{
            .io_cap = .no_input_no_output,
            .auth_req = AuthReq.bonding | AuthReq.sc,
            .max_enc_key_size = 7,
        } });
        const step = try resp.handlePdu(1, .peripheral, .public, local_addr, .public, peer_addr, req_raw, rng, &bonds);
        try testing.expectEqual(State.failed, resp.state);
        try testing.expectEqual(Reason.encryption_key_size, step.event.pairing_failed.reason);
    }

    // 3. Passkey failure clears passkey, increments backoff, and blocks reuse until regenerated.
    {
        var resp = Session{
            .local_features = .{
                .io_cap = .display_only,
                .auth_req = AuthReq.bonding | AuthReq.sc | AuthReq.mitm,
            },
        };
        try resp.setPasskey(123456);
        var pdu_buf: [70]u8 = undefined;
        const req_raw = try encode(&pdu_buf, .{ .pairing_req = .{
            .io_cap = .keyboard_only,
            .auth_req = AuthReq.bonding | AuthReq.sc | AuthReq.mitm,
            .max_enc_key_size = 16,
        } });
        _ = try resp.handlePdu(1, .peripheral, .public, local_addr, .public, peer_addr, req_raw, rng, &bonds);
        // Send debug public key -> fails with invalid_parameters and invalidates passkey + zeroizes secrets.
        var pk_buf: [70]u8 = undefined;
        const dbg_pk = sc.PublicKey{ .x = sc.PublicKey.debug_x, .y = sc.PublicKey.debug_y };
        const pk_raw = try encode(&pk_buf, .{ .pairing_public_key = dbg_pk.toWire() });
        const fail_step = try resp.handlePdu(1, .peripheral, .public, local_addr, .public, peer_addr, pk_raw, rng, &bonds);
        try testing.expectEqual(Reason.invalid_parameters, fail_step.event.pairing_failed.reason);
        try testing.expectEqual(@as(u32, 0), resp.passkey);
        try testing.expect(resp.passkey_used);
        try testing.expect(resp.retryBackoffMs() >= 1000);
        for (resp.dhkey) |b| try testing.expectEqual(@as(u8, 0), b);
        for (resp.ltk_be) |b| try testing.expectEqual(@as(u8, 0), b);

        // Retrying without regenerating passkey is rejected with repeated_attempts.
        const retry_step = try resp.handlePdu(1, .peripheral, .public, local_addr, .public, peer_addr, req_raw, rng, &bonds);
        try testing.expectEqual(Reason.repeated_attempts, retry_step.event.pairing_failed.reason);

        // Regenerating a fresh passkey re-enables pairing.
        const fresh_pk = resp.regeneratePasskey(rng);
        try testing.expect(fresh_pk < 1_000_000);
        try testing.expect(!resp.passkey_used);
    }
}
