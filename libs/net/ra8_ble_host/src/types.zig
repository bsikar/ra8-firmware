//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fundamental Bluetooth Low Energy types, bounded static containers, and
//! hardware-agnostic transport/RNG interfaces. Zero heap allocation.

const std = @import("std");

/// Maximum supported concurrent LE connections.
pub const max_connections: usize = 4;

/// Maximum supported ATT/L2CAP payload MTU.
pub const max_att_mtu: u16 = 247;
pub const default_att_mtu: u16 = 23;

/// Maximum HCI command parameter payload (Core v5.4 Vol 4 Part E 5.4.1).
pub const max_hci_cmd_params: usize = 255;
pub const max_hci_evt_params: usize = 255;
pub const max_hci_acl_payload: usize = 251;
pub const max_h4_packet: usize = 5 + max_hci_acl_payload;

/// Maximum legacy advertising/scan-response data length.
pub const max_adv_data: usize = 31;

/// Common error union across all BLE stack layers.
pub const BleError = error{
    BufferTooSmall,
    InvalidLength,
    InvalidPacketType,
    InvalidOpcode,
    InvalidParameter,
    InvalidState,
    InvalidAddress,
    InvalidUuid,
    InvalidHandle,
    InvalidMtu,
    InvalidPdu,
    InvalidPublicKey,
    QueueFull,
    NoCredits,
    OutOfResources,
    NotFound,
    NotConnected,
    NotSupported,
    PermissionDenied,
    InsufficientEncryption,
    InsufficientAuthentication,
    CreditOverflow,
    ConfirmMismatch,
    DhKeyCheckFailed,
    PairingFailed,
    TransportFailed,
    Truncated,
};

/// Bluetooth LE address type (Core v5.4 Vol 4 Part E).
pub const AddrType = enum(u8) {
    public = 0x00,
    random = 0x01,
    public_identity = 0x02,
    random_identity = 0x03,

    pub fn fromByte(b: u8) BleError!AddrType {
        return switch (b) {
            0x00 => .public,
            0x01 => .random,
            0x02 => .public_identity,
            0x03 => .random_identity,
            else => error.InvalidParameter,
        };
    }

    /// Returns 0 for public/public_identity, 1 for random/random_identity (SMP).
    pub fn smpAddrTypeBit(self: AddrType) u8 {
        return switch (self) {
            .public, .public_identity => 0x00,
            .random, .random_identity => 0x01,
        };
    }
};

/// 48-bit Bluetooth Device Address stored in wire order (LSB first).
pub const BdAddr = struct {
    bytes: [6]u8 = .{ 0, 0, 0, 0, 0, 0 },

    pub const zero: BdAddr = .{};

    pub fn eql(self: BdAddr, other: BdAddr) bool {
        return std.mem.eql(u8, &self.bytes, &other.bytes);
    }

    pub fn isZero(self: BdAddr) bool {
        return self.eql(zero);
    }

    /// Encode as 7-byte SMP address format (1-byte addr_type + 6-byte MSB-first addr).
    pub fn toSmpAddr(self: BdAddr, addr_type: AddrType) [7]u8 {
        return .{
            addr_type.smpAddrTypeBit(),
            self.bytes[5],
            self.bytes[4],
            self.bytes[3],
            self.bytes[2],
            self.bytes[1],
            self.bytes[0],
        };
    }
};

/// Typed address pairing a 48-bit address with its type.
pub const TypedAddr = struct {
    addr_type: AddrType = .public,
    addr: BdAddr = BdAddr.zero,

    pub fn eql(self: TypedAddr, other: TypedAddr) bool {
        return self.addr_type == other.addr_type and self.addr.eql(other.addr);
    }
};

/// Bluetooth Base UUID (LSB-first wire order):
/// 00000000-0000-1000-8000-00805F9B34FB
pub const bluetooth_base_uuid: [16]u8 = .{
    0xFB, 0x34, 0x9B, 0x5F, 0x80, 0x00, 0x00, 0x80,
    0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
};

/// Bluetooth UUID supporting compact 16-bit and full 128-bit (LSB-first) forms.
pub const Uuid = union(enum) {
    uuid16: u16,
    uuid128: [16]u8,

    pub fn from16(val: u16) Uuid {
        return .{ .uuid16 = val };
    }

    pub fn from128(bytes_le: [16]u8) Uuid {
        return .{ .uuid128 = bytes_le };
    }

    /// Expand a 16-bit UUID to its canonical 128-bit little-endian form.
    pub fn to128(self: Uuid) [16]u8 {
        return switch (self) {
            .uuid16 => |v| blk: {
                var out = bluetooth_base_uuid;
                out[12] = @truncate(v);
                out[13] = @truncate(v >> 8);
                break :blk out;
            },
            .uuid128 => |b| b,
        };
    }

    pub fn eql(self: Uuid, other: Uuid) bool {
        return switch (self) {
            .uuid16 => |a| switch (other) {
                .uuid16 => |b| a == b,
                .uuid128 => |b| std.mem.eql(u8, &self.to128(), &b),
            },
            .uuid128 => |a| switch (other) {
                .uuid16 => std.mem.eql(u8, &a, &other.to128()),
                .uuid128 => |b| std.mem.eql(u8, &a, &b),
            },
        };
    }

    pub fn wireLen(self: Uuid) usize {
        return switch (self) {
            .uuid16 => 2,
            .uuid128 => 16,
        };
    }

    pub fn encode(self: Uuid, out: []u8) BleError!usize {
        const n = self.wireLen();
        if (out.len < n) return error.BufferTooSmall;
        switch (self) {
            .uuid16 => |v| writeU16Le(out[0..2], v),
            .uuid128 => |b| @memcpy(out[0..16], &b),
        }
        return n;
    }

    pub fn decode(bytes: []const u8) BleError!Uuid {
        if (bytes.len == 2) {
            return .{ .uuid16 = readU16Le(bytes[0..2]) };
        }
        if (bytes.len == 16) {
            var b: [16]u8 = undefined;
            @memcpy(&b, bytes[0..16]);
            return .{ .uuid128 = b };
        }
        return error.InvalidUuid;
    }
};

/// Connection role.
pub const Role = enum(u8) {
    central = 0x00,
    peripheral = 0x01,

    pub fn fromByte(b: u8) BleError!Role {
        return switch (b) {
            0x00 => .central,
            0x01 => .peripheral,
            else => error.InvalidParameter,
        };
    }
};

/// Link security level (Core v5.4 Vol 3 Part C 10.2).
pub const SecurityLevel = enum(u8) {
    /// Mode 1 Level 1: No security (no authentication, no encryption).
    none = 0,
    /// Mode 1 Level 2: Unauthenticated pairing with encryption.
    encrypted = 1,
    /// Mode 1 Level 3: Authenticated pairing with encryption.
    authenticated = 2,
    /// Mode 1 Level 4: Authenticated LE Secure Connections with 128-bit key.
    lesc_authenticated = 3,

    pub fn meets(self: SecurityLevel, required: SecurityLevel) bool {
        return @backingInt(self) >= @backingInt(required);
    }
};

/// Hardware-agnostic H4 HCI transport vtable.
pub const Transport = struct {
    ctx: ?*anyopaque = null,
    /// Transmit a single complete H4 packet (`[type][header][payload]`).
    send_h4: *const fn (ctx: ?*anyopaque, h4_pkt: []const u8) BleError!void,

    pub fn send(self: Transport, h4_pkt: []const u8) BleError!void {
        return self.send_h4(self.ctx, h4_pkt);
    }
};

/// Hardware-agnostic CSPRNG / TRNG interface for SMP nonces and P-256 keys.
pub const Rng = struct {
    ctx: ?*anyopaque = null,
    fill_bytes: *const fn (ctx: ?*anyopaque, out: []u8) void,

    pub fn fill(self: Rng, out: []u8) void {
        self.fill_bytes(self.ctx, out);
    }
};

/// Bounded zero-heap circular queue.
pub fn FixedQueue(comptime T: type, comptime capacity: usize) type {
    comptime {
        if (capacity == 0) @compileError("FixedQueue capacity must be > 0");
    }
    return struct {
        const Self = @This();

        items: [capacity]T = undefined,
        head: usize = 0,
        tail: usize = 0,
        count: usize = 0,

        pub fn len(self: *const Self) usize {
            return self.count;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.count == capacity;
        }

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.tail = 0;
            self.count = 0;
        }

        pub fn push(self: *Self, item: T) BleError!void {
            if (self.count >= capacity) return error.QueueFull;
            self.items[self.tail] = item;
            self.tail = (self.tail + 1) % capacity;
            self.count += 1;
        }

        pub fn peek(self: *const Self) ?*const T {
            if (self.count == 0) return null;
            return &self.items[self.head];
        }

        pub fn peekMut(self: *Self) ?*T {
            if (self.count == 0) return null;
            return &self.items[self.head];
        }

        pub fn pop(self: *Self) ?T {
            if (self.count == 0) return null;
            const item = self.items[self.head];
            self.head = (self.head + 1) % capacity;
            self.count -= 1;
            return item;
        }
    };
}

/// Bounded inline byte buffer (zero heap allocation).
pub fn StaticBuf(comptime capacity: usize) type {
    return struct {
        const Self = @This();

        data: [capacity]u8 = @splat(0),
        len: usize = 0,

        pub fn slice(self: *const Self) []const u8 {
            return self.data[0..self.len];
        }

        pub fn sliceMut(self: *Self) []u8 {
            return self.data[0..self.len];
        }

        pub fn clear(self: *Self) void {
            self.len = 0;
        }

        pub fn set(self: *Self, src: []const u8) BleError!void {
            if (src.len > capacity) return error.BufferTooSmall;
            @memcpy(self.data[0..src.len], src);
            self.len = src.len;
        }

        pub fn append(self: *Self, src: []const u8) BleError!void {
            if (src.len > capacity - self.len) return error.BufferTooSmall;
            @memcpy(self.data[self.len .. self.len + src.len], src);
            self.len += src.len;
        }

        pub fn appendByte(self: *Self, b: u8) BleError!void {
            if (self.len >= capacity) return error.BufferTooSmall;
            self.data[self.len] = b;
            self.len += 1;
        }
    };
}

pub inline fn readU16Le(buf: []const u8) u16 {
    return @as(u16, buf[0]) | (@as(u16, buf[1]) << 8);
}

pub inline fn writeU16Le(buf: []u8, val: u16) void {
    buf[0] = @truncate(val);
    buf[1] = @truncate(val >> 8);
}

pub inline fn readU32Le(buf: []const u8) u32 {
    return @as(u32, buf[0]) |
        (@as(u32, buf[1]) << 8) |
        (@as(u32, buf[2]) << 16) |
        (@as(u32, buf[3]) << 24);
}

pub inline fn writeU32Le(buf: []u8, val: u32) void {
    buf[0] = @truncate(val);
    buf[1] = @truncate(val >> 8);
    buf[2] = @truncate(val >> 16);
    buf[3] = @truncate(val >> 24);
}

pub inline fn readU64Le(buf: []const u8) u64 {
    return @as(u64, readU32Le(buf[0..4])) | (@as(u64, readU32Le(buf[4..8])) << 32);
}

pub inline fn writeU64Le(buf: []u8, val: u64) void {
    writeU32Le(buf[0..4], @truncate(val));
    writeU32Le(buf[4..8], @truncate(val >> 32));
}
