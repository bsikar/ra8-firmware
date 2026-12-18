//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DOTF open/close orchestration, region window and module stop
//! (RA8FW-581, was ra8_dotf_power.c). Pure: the DOTF primitives,
//! MSTP and logging come in through an `ops` value. HUM Ch 45.

pub const channel_count: u8 = 2;
/// Low 12 bits of CONVAREAST/CONVAREAD read as 0/1 (HUM 45.3.1/45.3.2).
pub const addr_low_mask: u32 = 0x0000_0FFF;
pub const iv_word_count = 4;
/// MSTPB16 (OSPI0+DOTF0), MSTPB17 (OSPI1+DOTF1): (reg_b << 8) | bit.
pub const mstp_ids = [channel_count]u16{ (1 << 8) | 16, (1 << 8) | 17 };

const ok: u16 = 0;
const invalid_arg: u16 = 0x103;

/// `ra8_dotf_region_t` (inc/ra8_dotf.h).
pub const Region = extern struct {
    start_addr: u32,
    end_addr: u32,
    key_index: u8,
    region_id: u8,
};

/// `ra8_dotf_key_handle_t` (inc/ra8_dotf.h).
pub const KeyHandle = extern struct {
    size: u32,
    key_index: u8,
    valid: u8,
    words: [8]u32,
};

/// `ra8_dotf_open_cfg_t` (inc/ra8_dotf.h).
pub const OpenCfg = extern struct {
    channel: u8,
    key: KeyHandle,
    iv_words: [iv_word_count]u32,
    region: Region,
    sca_level: u8,
    enable_after: bool,
};

pub fn channelInRange(channel: u8) bool {
    return channel < channel_count;
}

/// The 4 KiB-aligned window [start, start + len - 1], or null when it is
/// empty or unaligned. The end wraps like the C uint32 sum did.
pub fn window(start: u32, len: u32) ?Region {
    if (len == 0) return null;
    if (start & addr_low_mask != 0 or len & addr_low_mask != 0) return null;
    return .{ .start_addr = start, .end_addr = start +% len -% 1, .key_index = 0, .region_id = 0 };
}

/// RA8_RETURN_ON_ERROR: on error, log `msg` (then the code) and hand it up.
fn check(ops: anytype, err: u16, msg: [*:0]const u8) ?u16 {
    if (err == ok) return null;
    ops.fail(msg, err);
    return err;
}

/// ra8_dotf_open: validate + init, stage key/IV/region, SCA level, enable.
pub fn open(ops: anytype, cfg: *const OpenCfg) u16 {
    if (check(ops, validateInit(ops, cfg), "open: validate_init")) |e| return e;
    if (check(ops, stage(ops, cfg), "open: stage")) |e| return e;
    if (check(ops, finalise(ops, cfg), "open: finalise")) |e| return e;
    return ok;
}

fn validateInit(ops: anytype, cfg: *const OpenCfg) u16 {
    if (!channelInRange(cfg.channel)) return invalid_arg;
    // HUM Ch 45.6.1 p 3050: power on the block (idempotent).
    if (check(ops, ops.init(), "open: init")) |e| return e;
    return ok;
}

fn stage(ops: anytype, cfg: *const OpenCfg) u16 {
    const ch = cfg.channel;
    if (check(ops, ops.installKey(ch, &cfg.key), "open: install_key")) |e| return e;
    if (check(ops, ops.setIv(ch, &cfg.iv_words), "open: set_iv")) |e| return e;
    if (check(ops, ops.setRegion(ch, &cfg.region), "open: set_region")) |e| return e;
    if (check(ops, ops.selectRegion(ch, cfg.region.region_id), "open: select_region")) |e| return e;
    return ok;
}

fn finalise(ops: anytype, cfg: *const OpenCfg) u16 {
    if (check(ops, ops.setScaLevel(cfg.channel, cfg.sca_level), "open: set_sca_level")) |e| return e;
    if (cfg.enable_after) {
        if (check(ops, ops.enable(cfg.channel), "open: enable")) |e| return e;
    }
    return ok;
}

/// ra8_dotf_set_region_window: stage a 4 KiB-aligned window as region 0.
pub fn setRegionWindow(ops: anytype, channel: u8, start: u32, len: u32) u16 {
    if (!channelInRange(channel)) return invalid_arg;
    const r = window(start, len) orelse return invalid_arg;
    return ops.setRegion(channel, &r);
}

/// ra8_dotf_enter_stop: gate both channels; disable errors are ignored.
pub fn enterStop(ops: anytype) u16 {
    for (mstp_ids) |id| _ = ops.mstpDisable(id);
    return ok;
}

/// ra8_dotf_exit_stop: ungate both channels, stop at the first error.
pub fn exitStop(ops: anytype) u16 {
    for (mstp_ids) |id| {
        if (check(ops, ops.mstpEnable(id), "exit_stop: mstp enable failed")) |e| return e;
    }
    return ok;
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

/// Records each primitive call; `fail_at` makes that call number return 0x104.
const Fake = struct {
    calls: [16][]const u8 = undefined,
    count: usize = 0,
    fail_at: ?usize = null,
    logged: [8][*:0]const u8 = undefined,
    logs: usize = 0,
    region: test_sut.Region = undefined,

    fn hit(self: *Fake, name: []const u8) u16 {
        self.calls[self.count] = name;
        self.count += 1;
        if (self.fail_at == self.count) return 0x104;
        return 0;
    }
    pub fn init(self: *Fake) u16 {
        return self.hit("init");
    }
    pub fn installKey(self: *Fake, _: u8, _: *const test_sut.KeyHandle) u16 {
        return self.hit("key");
    }
    pub fn setIv(self: *Fake, _: u8, _: *const [test_sut.iv_word_count]u32) u16 {
        return self.hit("iv");
    }
    pub fn setRegion(self: *Fake, _: u8, r: *const test_sut.Region) u16 {
        self.region = r.*;
        return self.hit("region");
    }
    pub fn selectRegion(self: *Fake, _: u8, _: u8) u16 {
        return self.hit("select");
    }
    pub fn setScaLevel(self: *Fake, _: u8, _: u8) u16 {
        return self.hit("sca");
    }
    pub fn enable(self: *Fake, _: u8) u16 {
        return self.hit("enable");
    }
    pub fn mstpEnable(self: *Fake, _: u16) u16 {
        return self.hit("mstp_on");
    }
    pub fn mstpDisable(self: *Fake, _: u16) u16 {
        return self.hit("mstp_off");
    }
    pub fn fail(self: *Fake, msg: [*:0]const u8, _: u16) void {
        self.logged[self.logs] = msg;
        self.logs += 1;
    }
};

fn cfgFor(channel: u8, enable_after: bool) test_sut.OpenCfg {
    return std.mem.zeroInit(test_sut.OpenCfg, .{ .channel = channel, .enable_after = enable_after });
}

test "struct layouts match the C headers" {
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(test_sut.Region));
    try std.testing.expectEqual(@as(usize, 40), @sizeOf(test_sut.KeyHandle));
    try std.testing.expectEqual(@as(usize, 76), @sizeOf(test_sut.OpenCfg));
    try std.testing.expectEqual(@as(usize, 44), @offsetOf(test_sut.OpenCfg, "iv_words"));
    try std.testing.expectEqual(@as(usize, 60), @offsetOf(test_sut.OpenCfg, "region"));
    try std.testing.expectEqual(@as(usize, 73), @offsetOf(test_sut.OpenCfg, "enable_after"));
}

test "open runs every step in order and enables when asked" {
    var f = Fake{};
    const cfg = cfgFor(1, true);
    try std.testing.expectEqual(@as(u16, 0), test_sut.open(&f, &cfg));
    const want = [_][]const u8{ "init", "key", "iv", "region", "select", "sca", "enable" };
    try std.testing.expectEqual(want.len, f.count);
    for (want, 0..) |name, i| try std.testing.expectEqualStrings(name, f.calls[i]);
    try std.testing.expectEqual(@as(usize, 0), f.logs);
}

test "open skips enable when enable_after is false" {
    var f = Fake{};
    const cfg = cfgFor(0, false);
    try std.testing.expectEqual(@as(u16, 0), test_sut.open(&f, &cfg));
    try std.testing.expectEqual(@as(usize, 6), f.count);
}

test "open rejects a bad channel before touching hardware" {
    var f = Fake{};
    const cfg = cfgFor(2, true);
    try std.testing.expectEqual(@as(u16, 0x103), test_sut.open(&f, &cfg));
    try std.testing.expectEqual(@as(usize, 0), f.count);
    try std.testing.expectEqualStrings("open: validate_init", std.mem.span(f.logged[0]));
}

test "open stops at a failing step and logs inner then outer" {
    var f = Fake{ .fail_at = 3 };
    const cfg = cfgFor(0, true);
    try std.testing.expectEqual(@as(u16, 0x104), test_sut.open(&f, &cfg));
    try std.testing.expectEqual(@as(usize, 3), f.count);
    try std.testing.expectEqual(@as(usize, 2), f.logs);
    try std.testing.expectEqualStrings("open: set_iv", std.mem.span(f.logged[0]));
    try std.testing.expectEqualStrings("open: stage", std.mem.span(f.logged[1]));
}

test "window needs a non-empty 4 KiB-aligned span and ends inclusive" {
    try std.testing.expectEqual(@as(?test_sut.Region, null), test_sut.window(0x1000, 0));
    try std.testing.expectEqual(@as(?test_sut.Region, null), test_sut.window(0x1001, 0x1000));
    try std.testing.expectEqual(@as(?test_sut.Region, null), test_sut.window(0x1000, 0x0800));
    const r = test_sut.window(0x8000_0000, 0x2000).?;
    try std.testing.expectEqual(@as(u32, 0x8000_1FFF), r.end_addr);
    try std.testing.expectEqual(@as(u32, 0x0000_0FFF), test_sut.window(0xFFFF_F000, 0x2000).?.end_addr);
}

test "setRegionWindow checks the channel and stages region 0" {
    var f = Fake{};
    try std.testing.expectEqual(@as(u16, 0x103), test_sut.setRegionWindow(&f, 2, 0x1000, 0x1000));
    try std.testing.expectEqual(@as(u16, 0x103), test_sut.setRegionWindow(&f, 0, 0x1000, 0));
    try std.testing.expectEqual(@as(usize, 0), f.count);
    try std.testing.expectEqual(@as(u16, 0), test_sut.setRegionWindow(&f, 1, 0x3000, 0x1000));
    try std.testing.expectEqual(test_sut.Region{ .start_addr = 0x3000, .end_addr = 0x3FFF, .key_index = 0, .region_id = 0 }, f.region);
}

test "enterStop gates both channels and ignores errors" {
    var f = Fake{ .fail_at = 1 };
    try std.testing.expectEqual(@as(u16, 0), test_sut.enterStop(&f));
    try std.testing.expectEqual(@as(usize, 2), f.count);
    try std.testing.expectEqual(@as(u16, 0x110), test_sut.mstp_ids[0]);
    try std.testing.expectEqual(@as(u16, 0x111), test_sut.mstp_ids[1]);
}

test "exitStop stops at the first enable error" {
    var ok_fake = Fake{};
    try std.testing.expectEqual(@as(u16, 0), test_sut.exitStop(&ok_fake));
    try std.testing.expectEqual(@as(usize, 2), ok_fake.count);
    var f = Fake{ .fail_at = 1 };
    try std.testing.expectEqual(@as(u16, 0x104), test_sut.exitStop(&f));
    try std.testing.expectEqual(@as(usize, 1), f.count);
    try std.testing.expectEqualStrings("exit_stop: mstp enable failed", std.mem.span(f.logged[0]));
}
