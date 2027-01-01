//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone fw_secure_app persistent vault reboot round-trip demo (RA8FW-2665).

const std = @import("std");
const board = @import("ra8_board");
const sec_app = @import("fw_secure_app");

const vault = sec_app.vault;
const Err = sec_app.vocab.Err;
const ok: u16 = 0;

const SimSecureMram = struct {
    data: [vault.StorageLayout.image_bytes]u8 = @splat(0xFF),
    has_data: bool = false,
    write_calls: u32 = 0,
    erase_calls: u32 = 0,
    wrap_key: [32]u8 = .{
        0x51, 0xA2, 0x19, 0x7E, 0xC4, 0x0B, 0x8D, 0x33,
        0x90, 0x2F, 0xE6, 0x45, 0x11, 0xB8, 0x6A, 0xD7,
        0x3C, 0x81, 0x5E, 0x09, 0xF2, 0x4A, 0x73, 0xC0,
        0x68, 0x1D, 0xAF, 0x94, 0x27, 0xE1, 0x55, 0x8B,
    },

    fn read(ctx: ?*anyopaque, dst: []u8) Err {
        const self: *SimSecureMram = @ptrCast(@alignCast(ctx.?));
        if (!self.has_data) return .no_data;
        if (dst.len != self.data.len) return .invalid_size;
        @memcpy(dst, &self.data);
        return .ok;
    }

    fn write(ctx: ?*anyopaque, src: []const u8) Err {
        const self: *SimSecureMram = @ptrCast(@alignCast(ctx.?));
        if (src.len != self.data.len) return .invalid_size;
        @memcpy(&self.data, src);
        self.has_data = true;
        self.write_calls += 1;
        return .ok;
    }

    fn erase(ctx: ?*anyopaque) Err {
        const self: *SimSecureMram = @ptrCast(@alignCast(ctx.?));
        @memset(&self.data, 0xFF);
        self.has_data = false;
        self.erase_calls += 1;
        return .ok;
    }

    fn wrap(ctx: ?*anyopaque, domain_id: u16, plain: *const [32]u8, wrapped: *[48]u8) Err {
        const self: *SimSecureMram = @ptrCast(@alignCast(ctx.?));
        const mask_lo: u8 = @truncate(domain_id);
        const mask_hi: u8 = @truncate(domain_id >> 8);
        for (0..32) |i| {
            wrapped[i] = plain[i] ^ self.wrap_key[i] ^ mask_lo ^ mask_hi ^ @as(u8, @intCast(i));
        }
        var h = std.crypto.hash.sha2.Sha256.init(.{});
        h.update(&self.wrap_key);
        h.update(std.mem.asBytes(&domain_id));
        h.update(wrapped[0..32]);
        var tag: [32]u8 = undefined;
        h.final(&tag);
        @memcpy(wrapped[32..48], tag[0..16]);
        return .ok;
    }

    fn unwrap(ctx: ?*anyopaque, domain_id: u16, wrapped: *const [48]u8, plain: *[32]u8) Err {
        const self: *SimSecureMram = @ptrCast(@alignCast(ctx.?));
        var h = std.crypto.hash.sha2.Sha256.init(.{});
        h.update(&self.wrap_key);
        h.update(std.mem.asBytes(&domain_id));
        h.update(wrapped[0..32]);
        var tag: [32]u8 = undefined;
        h.final(&tag);
        if (!std.crypto.timing_safe.eql([16]u8, tag[0..16].*, wrapped[32..48].*)) return .invalid_arg;
        const mask_lo: u8 = @truncate(domain_id);
        const mask_hi: u8 = @truncate(domain_id >> 8);
        for (0..32) |i| {
            plain[i] = wrapped[i] ^ self.wrap_key[i] ^ mask_lo ^ mask_hi ^ @as(u8, @intCast(i));
        }
        return .ok;
    }

    fn backend(self: *SimSecureMram) vault.StorageBackend {
        return .{
            .read = read,
            .write = write,
            .erase = erase,
            .wrap = wrap,
            .unwrap = unwrap,
            .ctx = self,
        };
    }
};

var g_mram: SimSecureMram = .{};

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn runVaultChecks() bool {
    vault.unregisterBackend();
    g_mram = .{};

    if (vault.registerBackend(g_mram.backend()) != .ok) return false;
    if (!vault.isAvailable() or !vault.hasPersistentBackend()) return false;
    if (vault.loadFromStorage() != .ok) return false;

    const slot_key: [32]u8 = @splat(0x42);
    const kak: [16]u8 = @splat(0x99);
    const chal: [32]u8 = @splat(0x13);
    if (vault.store(3, &slot_key) != .ok) return false;
    if (vault.setMacKey(&kak) != .ok) return false;
    if (!g_mram.has_data or g_mram.write_calls < 2) return false;
    if (std.mem.indexOf(u8, &g_mram.data, &slot_key) != null) return false;
    if (std.mem.indexOf(u8, &g_mram.data, &kak) != null) return false;

    var digest_before: [32]u8 = undefined;
    if (vault.sha256XorChallenge(3, &chal, &digest_before) != .ok) return false;

    vault.unregisterBackend();
    if (vault.registerBackend(g_mram.backend()) != .ok) return false;
    if (vault.loadFromStorage() != .ok) return false;

    var digest_after: [32]u8 = undefined;
    if (vault.sha256XorChallenge(3, &chal, &digest_after) != .ok) return false;
    if (!std.mem.eql(u8, &digest_before, &digest_after)) return false;

    var restored_kak: [32]u8 = @splat(0);
    var restored_len: u16 = 0;
    if (vault.loadMacKey(&restored_kak, &restored_len) != .ok) return false;
    if (restored_len != kak.len or !std.mem.eql(u8, &kak, restored_kak[0..kak.len])) return false;

    g_mram.data[vault.StorageLayout.header_bytes] ^= 0x01;
    if (vault.loadFromStorage() != .invalid_state) return false;

    if (vault.init() != .ok) return false;
    if (g_mram.has_data or g_mram.erase_calls < 1) return false;
    vault.unregisterBackend();
    return true;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    if (runVaultChecks()) {
        _ = board.console.write("secure_app_vault_persist_demo: ALL PASS (wrap+reboot+tamper+erase)\r\n");
    } else {
        _ = board.console.write("secure_app_vault_persist_demo: FAIL\r\n");
    }
    halt();
}
