//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared MMIO register-access and dependency-injection seam for `ra8_hal`,
//! `ra8_mpu`, `if_ra8_cgc`, and `if_ra8_gpt`.
//!
//! Freestanding Arm builds use zero-overhead volatile MMIO (`AbsMmio`,
//! `FixedMmio`, `OffsetMmio`, or `MmioBus.hardware()`). Host unit tests inject
//! an in-memory register bank (`ByteBank` or `SparseBank`) without depending
//! on `ra8_fake_mmap.o`.

const std = @import("std");
const periph_alias = @import("periph_alias.zig");

/// Runtime-injectable MMIO register bus (vtable DI seam).
pub const MmioBus = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read8: *const fn (ptr: *anyopaque, addr: usize) u8,
        write8: *const fn (ptr: *anyopaque, addr: usize, val: u8) void,
        read16: *const fn (ptr: *anyopaque, addr: usize) u16,
        write16: *const fn (ptr: *anyopaque, addr: usize, val: u16) void,
        read32: *const fn (ptr: *anyopaque, addr: usize) u32,
        write32: *const fn (ptr: *anyopaque, addr: usize, val: u32) void,
    };

    pub inline fn read8(self: MmioBus, addr: usize) u8 {
        return self.vtable.read8(self.ptr, addr);
    }

    pub inline fn write8(self: MmioBus, addr: usize, val: u8) void {
        self.vtable.write8(self.ptr, addr, val);
    }

    pub inline fn read16(self: MmioBus, addr: usize) u16 {
        return self.vtable.read16(self.ptr, addr);
    }

    pub inline fn write16(self: MmioBus, addr: usize, val: u16) void {
        self.vtable.write16(self.ptr, addr, val);
    }

    pub inline fn read32(self: MmioBus, addr: usize) u32 {
        return self.vtable.read32(self.ptr, addr);
    }

    pub inline fn write32(self: MmioBus, addr: usize, val: u32) void {
        self.vtable.write32(self.ptr, addr, val);
    }

    pub inline fn rmw8(self: MmioBus, addr: usize, clear_mask: u8, set_mask: u8) void {
        self.write8(addr, (self.read8(addr) & ~clear_mask) | set_mask);
    }

    pub inline fn rmw16(self: MmioBus, addr: usize, clear_mask: u16, set_mask: u16) void {
        self.write16(addr, (self.read16(addr) & ~clear_mask) | set_mask);
    }

    pub inline fn rmw32(self: MmioBus, addr: usize, clear_mask: u32, set_mask: u32) void {
        self.write32(addr, (self.read32(addr) & ~clear_mask) | set_mask);
    }

    const hw_vtable: VTable = .{
        .read8 = struct {
            fn f(_: *anyopaque, addr: usize) u8 {
                return @as(*volatile u8, @ptrFromInt(addr)).*;
            }
        }.f,
        .write8 = struct {
            fn f(_: *anyopaque, addr: usize, val: u8) void {
                @as(*volatile u8, @ptrFromInt(addr)).* = val;
            }
        }.f,
        .read16 = struct {
            fn f(_: *anyopaque, addr: usize) u16 {
                return @as(*volatile u16, @ptrFromInt(addr)).*;
            }
        }.f,
        .write16 = struct {
            fn f(_: *anyopaque, addr: usize, val: u16) void {
                @as(*volatile u16, @ptrFromInt(addr)).* = val;
            }
        }.f,
        .read32 = struct {
            fn f(_: *anyopaque, addr: usize) u32 {
                return @as(*volatile u32, @ptrFromInt(addr)).*;
            }
        }.f,
        .write32 = struct {
            fn f(_: *anyopaque, addr: usize, val: u32) void {
                @as(*volatile u32, @ptrFromInt(addr)).* = val;
            }
        }.f,
    };

    const dummy_token: u8 = 0;

    const hw_ns_vtable: VTable = .{
        .read8 = struct {
            fn f(_: *anyopaque, addr: usize) u8 {
                return @as(*volatile u8, @ptrFromInt(periph_alias.resolve(addr, true))).*;
            }
        }.f,
        .write8 = struct {
            fn f(_: *anyopaque, addr: usize, val: u8) void {
                @as(*volatile u8, @ptrFromInt(periph_alias.resolve(addr, true))).* = val;
            }
        }.f,
        .read16 = struct {
            fn f(_: *anyopaque, addr: usize) u16 {
                return @as(*volatile u16, @ptrFromInt(periph_alias.resolve(addr, true))).*;
            }
        }.f,
        .write16 = struct {
            fn f(_: *anyopaque, addr: usize, val: u16) void {
                @as(*volatile u16, @ptrFromInt(periph_alias.resolve(addr, true))).* = val;
            }
        }.f,
        .read32 = struct {
            fn f(_: *anyopaque, addr: usize) u32 {
                return @as(*volatile u32, @ptrFromInt(periph_alias.resolve(addr, true))).*;
            }
        }.f,
        .write32 = struct {
            fn f(_: *anyopaque, addr: usize, val: u32) void {
                @as(*volatile u32, @ptrFromInt(periph_alias.resolve(addr, true))).* = val;
            }
        }.f,
    };

    /// Hardware volatile MMIO bus for freestanding Arm execution.
    pub fn hardware() MmioBus {
        return .{
            .ptr = @ptrCast(@constCast(&dummy_token)),
            .vtable = &hw_vtable,
        };
    }

    /// Hardware volatile MMIO bus selecting Secure or Non-secure peripheral alias routing.
    pub fn hardwareWithNs(comptime ns: bool) MmioBus {
        return .{
            .ptr = @ptrCast(@constCast(&dummy_token)),
            .vtable = if (ns) &hw_ns_vtable else &hw_vtable,
        };
    }
};

/// Zero-size comptime MMIO accessor taking absolute addresses.
pub const AbsMmio = struct {
    pub inline fn read8(_: anytype, addr: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(addr)).*;
    }

    pub inline fn write8(_: anytype, addr: usize, val: u8) void {
        @as(*volatile u8, @ptrFromInt(addr)).* = val;
    }

    pub inline fn read16(_: anytype, addr: usize) u16 {
        return @as(*volatile u16, @ptrFromInt(addr)).*;
    }

    pub inline fn write16(_: anytype, addr: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(addr)).* = val;
    }

    pub inline fn read32(_: anytype, addr: usize) u32 {
        return @as(*volatile u32, @ptrFromInt(addr)).*;
    }

    pub inline fn write32(_: anytype, addr: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(addr)).* = val;
    }

    pub inline fn rmw8(self: anytype, addr: usize, clear_mask: u8, set_mask: u8) void {
        self.write8(addr, (self.read8(addr) & ~clear_mask) | set_mask);
    }

    pub inline fn rmw16(self: anytype, addr: usize, clear_mask: u16, set_mask: u16) void {
        self.write16(addr, (self.read16(addr) & ~clear_mask) | set_mask);
    }

    pub inline fn rmw32(self: anytype, addr: usize, clear_mask: u32, set_mask: u32) void {
        self.write32(addr, (self.read32(addr) & ~clear_mask) | set_mask);
    }
};

/// Zero-size comptime MMIO accessor offset from a fixed hardware base address.
pub fn FixedMmio(comptime base: usize) type {
    return struct {
        const Self = @This();

        pub inline fn read8(_: anytype, off: usize) u8 {
            return @as(*volatile u8, @ptrFromInt(base + off)).*;
        }

        pub inline fn write8(_: anytype, off: usize, val: u8) void {
            @as(*volatile u8, @ptrFromInt(base + off)).* = val;
        }

        pub inline fn read16(_: anytype, off: usize) u16 {
            return @as(*volatile u16, @ptrFromInt(base + off)).*;
        }

        pub inline fn write16(_: anytype, off: usize, val: u16) void {
            @as(*volatile u16, @ptrFromInt(base + off)).* = val;
        }

        pub inline fn read32(_: anytype, off: usize) u32 {
            return @as(*volatile u32, @ptrFromInt(base + off)).*;
        }

        pub inline fn write32(_: anytype, off: usize, val: u32) void {
            @as(*volatile u32, @ptrFromInt(base + off)).* = val;
        }

        pub inline fn rmw8(self: anytype, off: usize, clear_mask: u8, set_mask: u8) void {
            self.write8(off, (self.read8(off) & ~clear_mask) | set_mask);
        }

        pub inline fn rmw16(self: anytype, off: usize, clear_mask: u16, set_mask: u16) void {
            self.write16(off, (self.read16(off) & ~clear_mask) | set_mask);
        }

        pub inline fn rmw32(self: anytype, off: usize, clear_mask: u32, set_mask: u32) void {
            self.write32(off, (self.read32(off) & ~clear_mask) | set_mask);
        }
    };
}

/// Runtime-base volatile MMIO accessor offset from `self.base`.
pub const OffsetMmio = struct {
    base: usize,

    pub inline fn read8(self: OffsetMmio, off: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(self.base + off)).*;
    }

    pub inline fn write8(self: OffsetMmio, off: usize, val: u8) void {
        @as(*volatile u8, @ptrFromInt(self.base + off)).* = val;
    }

    pub inline fn read16(self: OffsetMmio, off: usize) u16 {
        return @as(*volatile u16, @ptrFromInt(self.base + off)).*;
    }

    pub inline fn write16(self: OffsetMmio, off: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(self.base + off)).* = val;
    }

    pub inline fn read32(self: OffsetMmio, off: usize) u32 {
        return @as(*volatile u32, @ptrFromInt(self.base + off)).*;
    }

    pub inline fn write32(self: OffsetMmio, off: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(self.base + off)).* = val;
    }

    pub inline fn rmw8(self: OffsetMmio, off: usize, clear_mask: u8, set_mask: u8) void {
        self.write8(off, (self.read8(off) & ~clear_mask) | set_mask);
    }

    pub inline fn rmw16(self: OffsetMmio, off: usize, clear_mask: u16, set_mask: u16) void {
        self.write16(off, (self.read16(off) & ~clear_mask) | set_mask);
    }

    pub inline fn rmw32(self: OffsetMmio, off: usize, clear_mask: u32, set_mask: u32) void {
        self.write32(off, (self.read32(off) & ~clear_mask) | set_mask);
    }
};

/// Zero-size comptime MMIO accessor taking absolute addresses with optional
/// IDAU bit[28]=1 Non-secure alias routing for NS-eligible peripherals.
pub fn NsAbsMmio(comptime ns: bool) type {
    return struct {
        pub const ns_alias: bool = ns;

        pub inline fn resolveAddr(addr: usize) usize {
            return periph_alias.resolve(addr, ns);
        }

        pub inline fn read8(_: anytype, addr: usize) u8 {
            return @as(*volatile u8, @ptrFromInt(resolveAddr(addr))).*;
        }

        pub inline fn write8(_: anytype, addr: usize, val: u8) void {
            @as(*volatile u8, @ptrFromInt(resolveAddr(addr))).* = val;
        }

        pub inline fn read16(_: anytype, addr: usize) u16 {
            return @as(*volatile u16, @ptrFromInt(resolveAddr(addr))).*;
        }

        pub inline fn write16(_: anytype, addr: usize, val: u16) void {
            @as(*volatile u16, @ptrFromInt(resolveAddr(addr))).* = val;
        }

        pub inline fn read32(_: anytype, addr: usize) u32 {
            return @as(*volatile u32, @ptrFromInt(resolveAddr(addr))).*;
        }

        pub inline fn write32(_: anytype, addr: usize, val: u32) void {
            @as(*volatile u32, @ptrFromInt(resolveAddr(addr))).* = val;
        }

        pub inline fn rmw8(self: anytype, addr: usize, clear_mask: u8, set_mask: u8) void {
            self.write8(addr, (self.read8(addr) & ~clear_mask) | set_mask);
        }

        pub inline fn rmw16(self: anytype, addr: usize, clear_mask: u16, set_mask: u16) void {
            self.write16(addr, (self.read16(addr) & ~clear_mask) | set_mask);
        }

        pub inline fn rmw32(self: anytype, addr: usize, clear_mask: u32, set_mask: u32) void {
            self.write32(addr, (self.read32(addr) & ~clear_mask) | set_mask);
        }
    };
}

/// Zero-size comptime MMIO accessor offset from a fixed peripheral base address,
/// resolving NS-eligible addresses through IDAU bit[28]=1 when `ns` is true.
pub fn NsFixedMmio(comptime base: usize, comptime ns: bool) type {
    return struct {
        pub const ns_alias: bool = ns;
        pub const resolved_base: usize = periph_alias.resolve(base, ns);

        pub inline fn resolveAddr(off: usize) usize {
            return periph_alias.resolve(base + off, ns);
        }

        pub inline fn read8(_: anytype, off: usize) u8 {
            return @as(*volatile u8, @ptrFromInt(resolveAddr(off))).*;
        }

        pub inline fn write8(_: anytype, off: usize, val: u8) void {
            @as(*volatile u8, @ptrFromInt(resolveAddr(off))).* = val;
        }

        pub inline fn read16(_: anytype, off: usize) u16 {
            return @as(*volatile u16, @ptrFromInt(resolveAddr(off))).*;
        }

        pub inline fn write16(_: anytype, off: usize, val: u16) void {
            @as(*volatile u16, @ptrFromInt(resolveAddr(off))).* = val;
        }

        pub inline fn read32(_: anytype, off: usize) u32 {
            return @as(*volatile u32, @ptrFromInt(resolveAddr(off))).*;
        }

        pub inline fn write32(_: anytype, off: usize, val: u32) void {
            @as(*volatile u32, @ptrFromInt(resolveAddr(off))).* = val;
        }

        pub inline fn rmw8(self: anytype, off: usize, clear_mask: u8, set_mask: u8) void {
            self.write8(off, (self.read8(off) & ~clear_mask) | set_mask);
        }

        pub inline fn rmw16(self: anytype, off: usize, clear_mask: u16, set_mask: u16) void {
            self.write16(off, (self.read16(off) & ~clear_mask) | set_mask);
        }

        pub inline fn rmw32(self: anytype, off: usize, clear_mask: u32, set_mask: u32) void {
            self.write32(off, (self.read32(off) & ~clear_mask) | set_mask);
        }
    };
}

/// Runtime-base volatile MMIO accessor offset from `self.base` with optional
/// IDAU bit[28]=1 Non-secure alias routing for NS-eligible peripherals.
pub fn NsOffsetMmio(comptime ns: bool) type {
    return struct {
        const Self = @This();
        pub const ns_alias: bool = ns;

        base: usize,

        pub inline fn resolveAddr(self: Self, off: usize) usize {
            return periph_alias.resolve(self.base + off, ns);
        }

        pub inline fn read8(self: Self, off: usize) u8 {
            return @as(*volatile u8, @ptrFromInt(self.resolveAddr(off))).*;
        }

        pub inline fn write8(self: Self, off: usize, val: u8) void {
            @as(*volatile u8, @ptrFromInt(self.resolveAddr(off))).* = val;
        }

        pub inline fn read16(self: Self, off: usize) u16 {
            return @as(*volatile u16, @ptrFromInt(self.resolveAddr(off))).*;
        }

        pub inline fn write16(self: Self, off: usize, val: u16) void {
            @as(*volatile u16, @ptrFromInt(self.resolveAddr(off))).* = val;
        }

        pub inline fn read32(self: Self, off: usize) u32 {
            return @as(*volatile u32, @ptrFromInt(self.resolveAddr(off))).*;
        }

        pub inline fn write32(self: Self, off: usize, val: u32) void {
            @as(*volatile u32, @ptrFromInt(self.resolveAddr(off))).* = val;
        }

        pub inline fn rmw8(self: Self, off: usize, clear_mask: u8, set_mask: u8) void {
            self.write8(off, (self.read8(off) & ~clear_mask) | set_mask);
        }

        pub inline fn rmw16(self: Self, off: usize, clear_mask: u16, set_mask: u16) void {
            self.write16(off, (self.read16(off) & ~clear_mask) | set_mask);
        }

        pub inline fn rmw32(self: Self, off: usize, clear_mask: u32, set_mask: u32) void {
            self.write32(off, (self.read32(off) & ~clear_mask) | set_mask);
        }
    };
}

/// Contiguous byte-addressed fake register bank for host unit tests.
pub fn ByteBank(comptime size: usize) type {
    return struct {
        const Self = @This();

        base: usize = 0,
        bytes: [size]u8 = @splat(0),
        reads: usize = 0,
        writes: usize = 0,

        pub fn reset(self: *Self) void {
            @memset(&self.bytes, 0);
            self.reads = 0;
            self.writes = 0;
        }

        fn offset(self: *const Self, addr: usize, width: usize) ?usize {
            if (addr < self.base) return null;
            const off = addr - self.base;
            if (off + width > size) return null;
            return off;
        }

        pub fn read8(self: *Self, addr: usize) u8 {
            self.reads += 1;
            const off = self.offset(addr, 1) orelse return 0;
            return self.bytes[off];
        }

        pub fn write8(self: *Self, addr: usize, val: u8) void {
            self.writes += 1;
            const off = self.offset(addr, 1) orelse return;
            self.bytes[off] = val;
        }

        pub fn read16(self: *Self, addr: usize) u16 {
            self.reads += 1;
            const off = self.offset(addr, 2) orelse return 0;
            return std.mem.readInt(u16, self.bytes[off..][0..2], .little);
        }

        pub fn write16(self: *Self, addr: usize, val: u16) void {
            self.writes += 1;
            const off = self.offset(addr, 2) orelse return;
            std.mem.writeInt(u16, self.bytes[off..][0..2], val, .little);
        }

        pub fn read32(self: *Self, addr: usize) u32 {
            self.reads += 1;
            const off = self.offset(addr, 4) orelse return 0;
            return std.mem.readInt(u32, self.bytes[off..][0..4], .little);
        }

        pub fn write32(self: *Self, addr: usize, val: u32) void {
            self.writes += 1;
            const off = self.offset(addr, 4) orelse return;
            std.mem.writeInt(u32, self.bytes[off..][0..4], val, .little);
        }

        pub fn rmw8(self: *Self, addr: usize, clear_mask: u8, set_mask: u8) void {
            self.write8(addr, (self.read8(addr) & ~clear_mask) | set_mask);
        }

        pub fn rmw16(self: *Self, addr: usize, clear_mask: u16, set_mask: u16) void {
            self.write16(addr, (self.read16(addr) & ~clear_mask) | set_mask);
        }

        pub fn rmw32(self: *Self, addr: usize, clear_mask: u32, set_mask: u32) void {
            self.write32(addr, (self.read32(addr) & ~clear_mask) | set_mask);
        }

        const vtable: MmioBus.VTable = .{
            .read8 = struct {
                fn f(p: *anyopaque, addr: usize) u8 {
                    const s: *Self = @ptrCast(@alignCast(p));
                    return s.read8(addr);
                }
            }.f,
            .write8 = struct {
                fn f(p: *anyopaque, addr: usize, val: u8) void {
                    const s: *Self = @ptrCast(@alignCast(p));
                    s.write8(addr, val);
                }
            }.f,
            .read16 = struct {
                fn f(p: *anyopaque, addr: usize) u16 {
                    const s: *Self = @ptrCast(@alignCast(p));
                    return s.read16(addr);
                }
            }.f,
            .write16 = struct {
                fn f(p: *anyopaque, addr: usize, val: u16) void {
                    const s: *Self = @ptrCast(@alignCast(p));
                    s.write16(addr, val);
                }
            }.f,
            .read32 = struct {
                fn f(p: *anyopaque, addr: usize) u32 {
                    const s: *Self = @ptrCast(@alignCast(p));
                    return s.read32(addr);
                }
            }.f,
            .write32 = struct {
                fn f(p: *anyopaque, addr: usize, val: u32) void {
                    const s: *Self = @ptrCast(@alignCast(p));
                    s.write32(addr, val);
                }
            }.f,
        };

        pub fn bus(self: *Self) MmioBus {
            return .{ .ptr = @ptrCast(self), .vtable = &vtable };
        }
    };
}

/// Sparse address-keyed fake register bank for host unit tests covering
/// arbitrary non-contiguous hardware register addresses.
pub fn SparseBank(comptime cap: usize) type {
    return struct {
        const Self = @This();

        pub const Entry = struct {
            addr: usize = 0,
            val: u32 = 0,
            used: bool = false,
        };

        entries: [cap]Entry = @splat(.{}),
        reads: usize = 0,
        writes: usize = 0,

        pub fn reset(self: *Self) void {
            self.entries = @splat(.{});
            self.reads = 0;
            self.writes = 0;
        }

        pub fn get(self: *const Self, addr: usize) u32 {
            for (self.entries) |e| {
                if (e.used and e.addr == addr) return e.val;
            }
            return 0;
        }

        pub fn set(self: *Self, addr: usize, val: u32) void {
            for (&self.entries) |*e| {
                if (e.used and e.addr == addr) {
                    e.val = val;
                    return;
                }
            }
            for (&self.entries) |*e| {
                if (!e.used) {
                    e.* = .{ .addr = addr, .val = val, .used = true };
                    return;
                }
            }
            @panic("SparseBank capacity exceeded");
        }

        pub fn read32(self: *Self, addr: usize) u32 {
            self.reads += 1;
            return self.get(addr);
        }

        pub fn write32(self: *Self, addr: usize, val: u32) void {
            self.writes += 1;
            self.set(addr, val);
        }

        pub fn read16(self: *Self, addr: usize) u16 {
            return @truncate(self.read32(addr));
        }

        pub fn write16(self: *Self, addr: usize, val: u16) void {
            self.write32(addr, val);
        }

        pub fn read8(self: *Self, addr: usize) u8 {
            return @truncate(self.read32(addr));
        }

        pub fn write8(self: *Self, addr: usize, val: u8) void {
            self.write32(addr, val);
        }

        pub fn rmw8(self: *Self, addr: usize, clear_mask: u8, set_mask: u8) void {
            self.write8(addr, (self.read8(addr) & ~clear_mask) | set_mask);
        }

        pub fn rmw16(self: *Self, addr: usize, clear_mask: u16, set_mask: u16) void {
            self.write16(addr, (self.read16(addr) & ~clear_mask) | set_mask);
        }

        pub fn rmw32(self: *Self, addr: usize, clear_mask: u32, set_mask: u32) void {
            self.write32(addr, (self.read32(addr) & ~clear_mask) | set_mask);
        }

        const vtable: MmioBus.VTable = .{
            .read8 = struct {
                fn f(p: *anyopaque, addr: usize) u8 {
                    const s: *Self = @ptrCast(@alignCast(p));
                    return s.read8(addr);
                }
            }.f,
            .write8 = struct {
                fn f(p: *anyopaque, addr: usize, val: u8) void {
                    const s: *Self = @ptrCast(@alignCast(p));
                    s.write8(addr, val);
                }
            }.f,
            .read16 = struct {
                fn f(p: *anyopaque, addr: usize) u16 {
                    const s: *Self = @ptrCast(@alignCast(p));
                    return s.read16(addr);
                }
            }.f,
            .write16 = struct {
                fn f(p: *anyopaque, addr: usize, val: u16) void {
                    const s: *Self = @ptrCast(@alignCast(p));
                    s.write16(addr, val);
                }
            }.f,
            .read32 = struct {
                fn f(p: *anyopaque, addr: usize) u32 {
                    const s: *Self = @ptrCast(@alignCast(p));
                    return s.read32(addr);
                }
            }.f,
            .write32 = struct {
                fn f(p: *anyopaque, addr: usize, val: u32) void {
                    const s: *Self = @ptrCast(@alignCast(p));
                    s.write32(addr, val);
                }
            }.f,
        };

        pub fn bus(self: *Self) MmioBus {
            return .{ .ptr = @ptrCast(self), .vtable = &vtable };
        }
    };
}

/// Reusable test ops combining a `SparseBank` with MSTP and logging recorders.
pub fn FakeOps(comptime cap: usize) type {
    return struct {
        const Self = @This();
        pub const ok: u16 = 0;
        pub const err_null_ptr: u16 = 0x504;

        bank: SparseBank(cap) = .{},
        mstp_enable_rc: u16 = ok,
        mstp_disable_rc: u16 = ok,
        mstp_enables: u32 = 0,
        mstp_disables: u32 = 0,
        last_mstp_enable_id: u16 = 0,
        last_mstp_disable_id: u16 = 0,
        err_count: u32 = 0,
        warn_count: u32 = 0,
        info_count: u32 = 0,
        last_err_val: u32 = 0,
        last_info_val: u32 = 0,

        pub fn read8(self: *Self, addr: usize) u8 {
            return self.bank.read8(addr);
        }
        pub fn write8(self: *Self, addr: usize, val: u8) void {
            self.bank.write8(addr, val);
        }
        pub fn read16(self: *Self, addr: usize) u16 {
            return self.bank.read16(addr);
        }
        pub fn write16(self: *Self, addr: usize, val: u16) void {
            self.bank.write16(addr, val);
        }
        pub fn read32(self: *Self, addr: usize) u32 {
            return self.bank.read32(addr);
        }
        pub fn write32(self: *Self, addr: usize, val: u32) void {
            self.bank.write32(addr, val);
        }
        pub fn rmw8(self: *Self, addr: usize, clear_mask: u8, set_mask: u8) void {
            self.bank.rmw8(addr, clear_mask, set_mask);
        }
        pub fn rmw16(self: *Self, addr: usize, clear_mask: u16, set_mask: u16) void {
            self.bank.rmw16(addr, clear_mask, set_mask);
        }
        pub fn rmw32(self: *Self, addr: usize, clear_mask: u32, set_mask: u32) void {
            self.bank.rmw32(addr, clear_mask, set_mask);
        }
        pub fn mstpEnable(self: *Self, id: u16) u16 {
            self.mstp_enables += 1;
            self.last_mstp_enable_id = id;
            return self.mstp_enable_rc;
        }
        pub fn mstpDisable(self: *Self, id: u16) u16 {
            self.mstp_disables += 1;
            self.last_mstp_disable_id = id;
            return self.mstp_disable_rc;
        }
        pub fn err(self: *Self, _: [:0]const u8) void {
            self.err_count += 1;
        }
        pub fn logError(self: *Self, _: [:0]const u8) void {
            self.err_count += 1;
        }
        pub fn errVal(self: *Self, _: [:0]const u8, val: u32) void {
            self.err_count += 1;
            self.last_err_val = val;
        }
        pub fn logErrorVal(self: *Self, _: [:0]const u8, val: u32) void {
            self.err_count += 1;
            self.last_err_val = val;
        }
        pub fn warn(self: *Self, _: [:0]const u8) void {
            self.warn_count += 1;
        }
        pub fn logWarn(self: *Self, _: [:0]const u8) void {
            self.warn_count += 1;
        }
        pub fn info(self: *Self, _: [:0]const u8) void {
            self.info_count += 1;
        }
        pub fn logInfo(self: *Self, _: [:0]const u8) void {
            self.info_count += 1;
        }
        pub fn infoVal(self: *Self, _: [:0]const u8, val: u32) void {
            self.info_count += 1;
            self.last_info_val = val;
        }
        pub fn logInfoVal(self: *Self, _: [:0]const u8, val: u32) void {
            self.info_count += 1;
            self.last_info_val = val;
        }
        pub fn nullPtr(self: *Self, _: [:0]const u8) u16 {
            self.err_count += 1;
            return err_null_ptr;
        }
        pub fn dsb(_: *Self) void {}
        pub fn isb(_: *Self) void {}
        pub fn bus(self: *Self) MmioBus {
            return self.bank.bus();
        }
    };
}

/// Zero-cost no-op logging and MSTP methods for unit-test fakes.
/// Every method accepts `_: anytype` so test structs can alias them directly.
/// Contiguous 32-bit word-addressed fake register bank for host unit tests
/// (`mem[off / 4]`), also exposing an `MmioBus` vtable.
pub fn WordBank(comptime words: usize) type {
    return struct {
        const Self = @This();

        base: usize = 0,
        mem: [words]u32 = @splat(0),
        reads: usize = 0,
        writes: usize = 0,

        pub fn reset(self: *Self) void {
            self.mem = @splat(0);
            self.reads = 0;
            self.writes = 0;
        }

        fn index(self: *const Self, addr: usize) ?usize {
            if (addr < self.base) return null;
            const idx = (addr - self.base) / 4;
            if (idx >= words) return null;
            return idx;
        }

        pub fn read32(self: *Self, addr: usize) u32 {
            self.reads += 1;
            const idx = self.index(addr) orelse return 0;
            return self.mem[idx];
        }

        pub fn write32(self: *Self, addr: usize, val: u32) void {
            self.writes += 1;
            const idx = self.index(addr) orelse return;
            self.mem[idx] = val;
        }

        pub fn read16(self: *Self, addr: usize) u16 {
            return @truncate(self.read32(addr));
        }

        pub fn write16(self: *Self, addr: usize, val: u16) void {
            self.write32(addr, val);
        }

        pub fn read8(self: *Self, addr: usize) u8 {
            return @truncate(self.read32(addr));
        }

        pub fn write8(self: *Self, addr: usize, val: u8) void {
            self.write32(addr, val);
        }

        pub fn rmw32(self: *Self, addr: usize, clear_mask: u32, set_mask: u32) void {
            self.write32(addr, (self.read32(addr) & ~clear_mask) | set_mask);
        }

        const vtable: MmioBus.VTable = .{
            .read8 = struct {
                fn f(p: *anyopaque, addr: usize) u8 {
                    return @as(*Self, @ptrCast(@alignCast(p))).read8(addr);
                }
            }.f,
            .write8 = struct {
                fn f(p: *anyopaque, addr: usize, val: u8) void {
                    @as(*Self, @ptrCast(@alignCast(p))).write8(addr, val);
                }
            }.f,
            .read16 = struct {
                fn f(p: *anyopaque, addr: usize) u16 {
                    return @as(*Self, @ptrCast(@alignCast(p))).read16(addr);
                }
            }.f,
            .write16 = struct {
                fn f(p: *anyopaque, addr: usize, val: u16) void {
                    @as(*Self, @ptrCast(@alignCast(p))).write16(addr, val);
                }
            }.f,
            .read32 = struct {
                fn f(p: *anyopaque, addr: usize) u32 {
                    return @as(*Self, @ptrCast(@alignCast(p))).read32(addr);
                }
            }.f,
            .write32 = struct {
                fn f(p: *anyopaque, addr: usize, val: u32) void {
                    @as(*Self, @ptrCast(@alignCast(p))).write32(addr, val);
                }
            }.f,
        };

        pub fn bus(self: *Self) MmioBus {
            return .{ .ptr = @ptrCast(self), .vtable = &vtable };
        }
    };
}

pub const NoopOps = struct {
    pub const ok: u16 = 0;
    pub const err_null_ptr: u16 = 0x504;

    pub fn mstpEnable(_: anytype, _: u16) u16 {
        return ok;
    }
    pub fn mstpDisable(_: anytype, _: u16) u16 {
        return ok;
    }
    pub fn err(_: anytype, _: [:0]const u8) void {}
    pub fn logError(_: anytype, _: [:0]const u8) void {}
    pub fn errVal(_: anytype, _: [:0]const u8, _: u32) void {}
    pub fn logErrorVal(_: anytype, _: [:0]const u8, _: u32) void {}
    pub fn warn(_: anytype, _: [:0]const u8) void {}
    pub fn logWarn(_: anytype, _: [:0]const u8) void {}
    pub fn info(_: anytype, _: [:0]const u8) void {}
    pub fn logInfo(_: anytype, _: [:0]const u8) void {}
    pub fn infoVal(_: anytype, _: [:0]const u8, _: u32) void {}
    pub fn logInfoVal(_: anytype, _: [:0]const u8, _: u32) void {}
    pub fn nullPtr(_: anytype, _: [:0]const u8) u16 {
        return err_null_ptr;
    }
    pub fn dsb(_: anytype) void {}
    pub fn isb(_: anytype) void {}
};

test "ByteBank serves 8/16/32-bit reads, writes, and rmw via MmioBus" {
    var bank = ByteBank(32){ .base = 0x4000_0000 };
    const b = bank.bus();
    b.write32(0x4000_0000, 0x1122_3344);
    try std.testing.expectEqual(@as(u32, 0x1122_3344), b.read32(0x4000_0000));
    try std.testing.expectEqual(@as(u16, 0x3344), b.read16(0x4000_0000));
    try std.testing.expectEqual(@as(u8, 0x44), b.read8(0x4000_0000));
    b.rmw32(0x4000_0000, 0x0000_00FF, 0x0000_00AA);
    try std.testing.expectEqual(@as(u32, 0x1122_33AA), b.read32(0x4000_0000));
    try std.testing.expectEqual(@as(usize, 0), bank.read32(0x5000_0000));
}

test "SparseBank and FakeOps record register writes, mstp, and logs" {
    var ops = FakeOps(8){};
    const b = ops.bus();
    b.write32(0x4020_1000, 0xDEAD_BEEF);
    b.write16(0x4020_1004, 0xCAFE);
    b.write8(0x4020_1008, 0x5A);
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), ops.read32(0x4020_1000));
    try std.testing.expectEqual(@as(u16, 0xCAFE), ops.read16(0x4020_1004));
    try std.testing.expectEqual(@as(u8, 0x5A), ops.read8(0x4020_1008));
    try std.testing.expectEqual(@as(u16, 0), ops.mstpEnable(0x0305));
    try std.testing.expectEqual(@as(u16, 0x504), ops.nullPtr("null"));
    try std.testing.expectEqual(@as(u32, 1), ops.mstp_enables);
    try std.testing.expectEqual(@as(u32, 1), ops.err_count);
}

test "NsAbsMmio, NsFixedMmio, and NsOffsetMmio route NS-eligible addresses while preserving Secure-only blocks" {
    const AbsS = NsAbsMmio(false);
    const AbsNs = NsAbsMmio(true);
    try std.testing.expectEqual(@as(usize, 0x4035_8000), AbsS.resolveAddr(0x4035_8000));
    try std.testing.expectEqual(@as(usize, 0x5035_8000), AbsNs.resolveAddr(0x4035_8000));
    try std.testing.expectEqual(@as(usize, 0x4020_4004), AbsNs.resolveAddr(0x4020_4004));
    try std.testing.expectEqual(@as(usize, 0x4000_8010), AbsNs.resolveAddr(0x4000_8010));
    try std.testing.expectEqual(@as(usize, 0xE000_E380), AbsNs.resolveAddr(0xE000_E380));

    const FixS = NsFixedMmio(0x4001_E000, false);
    const FixNs = NsFixedMmio(0x4001_E000, true);
    try std.testing.expectEqual(@as(usize, 0x4001_E000), FixS.resolved_base);
    try std.testing.expectEqual(@as(usize, 0x5001_E000), FixNs.resolved_base);
    try std.testing.expectEqual(@as(usize, 0x5001_E3FA), FixNs.resolveAddr(0x3FA));
    try std.testing.expectEqual(@as(usize, 0x4001_E3C0), FixNs.resolveAddr(0x3C0));

    const OffS = NsOffsetMmio(false){ .base = 0x403C_A000 };
    const OffNs = NsOffsetMmio(true){ .base = 0x403C_A000 };
    try std.testing.expectEqual(@as(usize, 0x403C_A010), OffS.resolveAddr(0x10));
    try std.testing.expectEqual(@as(usize, 0x503C_A010), OffNs.resolveAddr(0x10));

    // Exercise tz_sar unit tests alongside mmio_bus in host test builds.
    std.testing.refAllDecls(@import("tz_sar.zig"));
}
