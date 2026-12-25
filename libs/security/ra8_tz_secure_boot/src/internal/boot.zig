//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The secure-boot progress counter and the host-side register capture.
//!
//! The sequencer's MMIO stores live in the ABI layer; what lives here is the
//! step a bench probe reads back, and the capture an off-target build keeps
//! in place of the stores so unit tests can assert what would have landed.

const regs = @import("regs.zig");

/// Progress markers stamped as the boot makes forward progress. The values
/// are the published contract a J-Link memprobe indexes against.
pub const Step = enum(u8) {
    idle = 0,
    sau_done = 1,
    prcr_unlocked = 2,
    ipcsar_written = 3,
    prcr_relocked = 4,
    blxns_armed = 5,
    branched = 6,
};

/// What an off-target build records instead of writing silicon.
pub const Host = struct {
    prcr_s_last: u16 = 0,
    prcr_unlock_count: u8 = 0,
    prcr_relock_count: u8 = 0,
    ipcsar_value: u32 = 0,
    ipcpar_value: u32 = 0,
    blxns_target: u32 = 0,
    blxns_msp_ns: u32 = 0,
    vtor_ns: u32 = 0,
    /// The last peripheral-security register written, and its value. PSAR
    /// addresses are a caller's argument rather than a fixed set, so the
    /// capture shadows whichever one the gate was pointed at.
    psar_addr: usize = 0,
    psar_value: u32 = 0,

    /// Record a 32-bit store. Addresses outside the documented set are
    /// ignored: no other 32-bit register is written through this path.
    pub fn write32(self: *Host, addr: usize, value: u32) void {
        switch (addr) {
            regs.Addr.ipcsar => self.ipcsar_value = value,
            regs.Addr.ipcpar => self.ipcpar_value = value,
            regs.Addr.vtor_ns => self.vtor_ns = value,
            else => {
                self.psar_addr = addr;
                self.psar_value = value;
            },
        }
    }

    /// Read a 32-bit register back. Only the PSAR shadow is readable: it is
    /// the one register this library reads after writing.
    pub fn read32(self: Host, addr: usize) u32 {
        if (addr == self.psar_addr) return self.psar_value;
        return 0;
    }

    /// Record a 16-bit store. PRCR_S is the only 16-bit writer, so the PRC4
    /// bit decides whether this opened or closed the gate.
    pub fn write16(self: *Host, value: u16) void {
        self.prcr_s_last = value;
        if (value & regs.Prcr.prc4 != 0) {
            self.prcr_unlock_count +|= 1;
        } else {
            self.prcr_relock_count +|= 1;
        }
    }

    /// True while every gate this run opened has been closed again.
    pub fn balanced(self: Host) bool {
        return self.prcr_unlock_count == self.prcr_relock_count;
    }
};

/// Live progress counter, readable at any point in the sequence.
pub var step: Step = .idle;

/// Live host capture; untouched on a target build.
pub var host: Host = .{};

/// Return both to their power-on values so a test starts from a known state.
pub fn reset() void {
    step = .idle;
    host = .{};
}

test "Host PRCR unlock counter saturates instead of wrapping back to balanced" {
    const std = @import("std");
    var cap: Host = .{};
    for (0..260) |_| {
        cap.write16(regs.Prcr.open);
    }
    try std.testing.expectEqual(@as(u8, 255), cap.prcr_unlock_count);
    try std.testing.expectEqual(@as(u8, 0), cap.prcr_relock_count);
    try std.testing.expect(!cap.balanced());

    cap.write32(0x4020_4004, 0xCAFE_BABE);
    try std.testing.expectEqual(@as(u32, 0xCAFE_BABE), cap.read32(0x4020_4004));
    try std.testing.expectEqual(@as(u32, 0), cap.read32(regs.Addr.ipcsar));
}
