//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.3/v5.4 Security Manager Protocol (SMP) PDU codec,
//! LE Secure Connections (LESC) pairing state machine (Initiator & Responder,
//! Just Works, Numeric Comparison, Passkey Entry), and static BondStore.
//! Zero heap allocation.

const std = @import("std");
const types = @import("types.zig");
const sc = @import("smp_crypto.zig");

pub const BleError = types.BleError;
pub const BdAddr = types.BdAddr;
pub const AddrType = types.AddrType;
pub const Role = types.Role;
pub const SecurityLevel = types.SecurityLevel;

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
    init_key_dist: u8 = 0x01,
    resp_key_dist: u8 = 0x01,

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

/// Stored LE Secure Connections bond entry.
pub const BondEntry = struct {
    in_use: bool = false,
    peer_addr_type: AddrType = .public,
    peer_addr: BdAddr = BdAddr.zero,
    /// LTK stored in HCI LSB-first wire order.
    ltk_le: [16]u8 = @splat(0),
    security: SecurityLevel = .encrypted,
};

pub const max_bonds: usize = 8;

/// Static zero-heap bond store keyed by peer address.
pub const BondStore = struct {
    entries: [max_bonds]BondEntry = @splat(.{}),

    pub fn clear(self: *BondStore) void {
        self.entries = @splat(.{});
    }

    pub fn put(self: *BondStore, addr_type: AddrType, addr: BdAddr, ltk_le: [16]u8, security: SecurityLevel) void {
        for (&self.entries) |*e| {
            if (e.in_use and e.peer_addr_type == addr_type and e.peer_addr.eql(addr)) {
                e.ltk_le = ltk_le;
                e.security = security;
                return;
            }
        }
        for (&self.entries) |*e| {
            if (!e.in_use) {
                e.* = .{
                    .in_use = true,
                    .peer_addr_type = addr_type,
                    .peer_addr = addr,
                    .ltk_le = ltk_le,
                    .security = security,
                };
                return;
            }
        }
        // Evict slot 0 if full (FIFO ring replacement).
        self.entries[0] = .{
            .in_use = true,
            .peer_addr_type = addr_type,
            .peer_addr = addr,
            .ltk_le = ltk_le,
            .security = security,
        };
    }

    pub fn find(self: *const BondStore, addr_type: AddrType, addr: BdAddr) ?BondEntry {
        for (self.entries) |e| {
            if (e.in_use and e.peer_addr_type == addr_type and e.peer_addr.eql(addr)) {
                return e;
            }
        }
        return null;
    }
};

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
    passkey_round: u5 = 0,
    numeric_value: u32 = 0,
    pending_peer_dhkey_check: ?[16]u8 = null,

    pub fn reset(self: *Session) void {
        const lf = self.local_features;
        self.* = .{ .local_features = lf };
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

    /// Process an inbound SMP PDU for `conn_handle`.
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
        const pdu = decode(raw) catch {
            self.conn_handle = conn_handle;
            return self.fail(.invalid_parameters);
        };

        if (pdu == .pairing_failed) {
            self.state = .failed;
            return .{ .event = .{ .pairing_failed = .{
                .conn_handle = conn_handle,
                .reason = pdu.pairing_failed,
            } } };
        }

        switch (pdu) {
            .pairing_req => |req| {
                if (role != .peripheral) return self.fail(.command_not_supported);
                if ((req.auth_req & AuthReq.sc) == 0) {
                    // Reject non-LESC legacy pairing (Core v5.4 Secure Connections Only).
                    self.conn_handle = conn_handle;
                    return self.fail(.authentication_requirements);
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
                self.state = .resp_wait_pub_key;

                var out = StepOutput{};
                try out.setPdu1(.{ .pairing_rsp = self.resp_features });
                return out;
            },

            .pairing_rsp => |rsp| {
                if (self.state != .init_wait_pairing_rsp) return self.fail(.unspecified);
                if ((rsp.auth_req & AuthReq.sc) == 0) return self.fail(.authentication_requirements);
                self.resp_features = rsp;
                self.method = selectLescMethod(self.init_features, self.resp_features);
                self.local_kp = try sc.KeyPair.generate(rng);
                self.has_local_kp = true;
                self.state = .init_wait_pub_key;

                var out = StepOutput{};
                try out.setPdu1(.{ .pairing_public_key = self.local_kp.public.toWire() });
                return out;
            },

            .pairing_public_key => |pk_wire| {
                const peer_pk = sc.PublicKey.fromWire(&pk_wire) catch {
                    return self.fail(.invalid_parameters);
                };
                if (self.state == .resp_wait_pub_key) {
                    self.local_kp = try sc.KeyPair.generate(rng);
                    self.has_local_kp = true;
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
                        // Just Works / Numeric Comparison: Responder immediately sends Cb = f4(PKbx, PKax, Nb, 0).
                        rng.fill(&self.nb);
                        const cb = sc.f4(self.local_kp.public.x, self.peer_pk.x, self.nb, 0x00);
                        try out.setPdu2(.{ .pairing_confirm = sc.reverseBytes(16, cb) });
                        self.state = .resp_wait_random;
                    }
                    return out;
                } else if (self.state == .init_wait_pub_key) {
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
                        // JW/NC: wait for Responder's Cb.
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
                    if (self.method == .passkey_entry) {
                        self.state = .init_wait_random;
                        var out = StepOutput{};
                        try out.setPdu1(.{ .pairing_random = sc.reverseBytes(16, self.na) });
                        return out;
                    } else {
                        // JW/NC: send Na and wait for Nb.
                        rng.fill(&self.na);
                        self.state = .init_wait_random;
                        var out = StepOutput{};
                        try out.setPdu1(.{ .pairing_random = sc.reverseBytes(16, self.na) });
                        return out;
                    }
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
                        // JW/NC: emit Nb.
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
                    // Peer confirmed slightly faster than local user; buffer Ea until local confirms.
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
                        bonds.put(self.peer_addr_type, self.peer_addr, ltk_le, sec);
                    }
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

            .security_req => return .{},
            .pairing_keypress_ntf => return .{},
            .pairing_failed => unreachable,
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
        // Responder confirmed.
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
            bonds.put(self.peer_addr_type, self.peer_addr, ltk_le, sec);
        }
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
