//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static SRAM heap allocator for NimBLE GATT/ATT tables (ra8_ble_host).

const npl = @import("nimble_npl_threadx.zig");

pub const pool_bytes: u32 = 8192;
pub const align_bytes: u32 = 8;
pub const max_blocks: u32 = 24;

pub const Block = struct {
    offset: u32 = 0,
    size: u32 = 0,
    used: bool = false,
};

pub const Heap = struct {
    pool: [pool_bytes]u8 align(align_bytes) = @splat(0),
    blocks: [max_blocks]Block = @splat(.{}),
    block_count: u32 = 0,
    inited: bool = false,

    pub fn initIfNeeded(self: *Heap) void {
        if (!self.inited) {
            self.blocks[0] = .{ .offset = 0, .size = pool_bytes, .used = false };
            self.block_count = 1;
            self.inited = true;
        }
    }

    pub fn alignSize(size: usize) u32 {
        if (size == 0) return align_bytes;
        if (size > pool_bytes) return 0;
        const s: u32 = @intCast(size);
        const m: u32 = align_bytes - 1;
        if (s > pool_bytes - m) return pool_bytes;
        return (s + m) & ~m;
    }

    fn findBlock(self: *const Heap, ptr: ?*const anyopaque) ?u32 {
        const p = ptr orelse return null;
        var i: u32 = 0;
        while (i < self.block_count) : (i += 1) {
            if (self.blocks[i].used and @as(*const anyopaque, @ptrCast(&self.pool[self.blocks[i].offset])) == p) {
                return i;
            }
        }
        return null;
    }

    fn splitBlock(self: *Heap, idx: u32, need: u32) void {
        const rem = self.blocks[idx].size - need;
        if (rem < align_bytes or self.block_count >= max_blocks) return;
        var j: u32 = self.block_count;
        while (j > idx + 1) : (j -= 1) {
            self.blocks[j] = self.blocks[j - 1];
        }
        self.blocks[idx].size = need;
        self.blocks[idx + 1] = .{
            .offset = self.blocks[idx].offset + need,
            .size = rem,
            .used = false,
        };
        self.block_count += 1;
    }

    fn removeBlock(self: *Heap, idx: u32) void {
        var j: u32 = idx;
        while (j + 1 < self.block_count) : (j += 1) {
            self.blocks[j] = self.blocks[j + 1];
        }
        if (self.block_count > 0) self.block_count -= 1;
    }

    fn coalesce(self: *Heap, idx: u32) void {
        if (idx + 1 < self.block_count and !self.blocks[idx + 1].used) {
            self.blocks[idx].size += self.blocks[idx + 1].size;
            self.removeBlock(idx + 1);
        }
        if (idx > 0 and !self.blocks[idx - 1].used) {
            self.blocks[idx - 1].size += self.blocks[idx].size;
            self.removeBlock(idx);
        }
    }

    pub fn mallocLocked(self: *Heap, need: u32) ?*anyopaque {
        self.initIfNeeded();
        if (need == 0) return null;
        var i: u32 = 0;
        while (i < self.block_count) : (i += 1) {
            if (!self.blocks[i].used and self.blocks[i].size >= need) {
                self.splitBlock(i, need);
                self.blocks[i].used = true;
                return @ptrCast(&self.pool[self.blocks[i].offset]);
            }
        }
        return null;
    }

    pub fn freeLocked(self: *Heap, ptr: ?*const anyopaque) void {
        const idx = self.findBlock(ptr) orelse return;
        self.blocks[idx].used = false;
        self.coalesce(idx);
    }

    pub fn reallocLocked(self: *Heap, ptr: ?*anyopaque, size: usize) ?*anyopaque {
        const p = ptr orelse return self.mallocLocked(alignSize(size));
        if (size == 0) {
            self.freeLocked(p);
            return null;
        }
        const need = alignSize(size);
        if (need == 0) return null;
        const idx = self.findBlock(p) orelse return null;
        if (self.blocks[idx].size >= need) {
            self.splitBlock(idx, need);
            return p;
        }
        if (idx + 1 < self.block_count and !self.blocks[idx + 1].used and
            self.blocks[idx].size + self.blocks[idx + 1].size >= need)
        {
            self.blocks[idx].size += self.blocks[idx + 1].size;
            self.removeBlock(idx + 1);
            self.splitBlock(idx, need);
            return p;
        }
        const old_off = self.blocks[idx].offset;
        const old_size = self.blocks[idx].size;
        const next = self.mallocLocked(need) orelse return null;
        const next_idx = self.findBlock(next) orelse return null;
        const next_off = self.blocks[next_idx].offset;
        const copy_bytes: usize = @min(old_size, need);
        @memcpy(self.pool[next_off..][0..copy_bytes], self.pool[old_off..][0..copy_bytes]);
        self.freeLocked(p);
        return next;
    }
};

var s_heap: Heap = .{};

pub fn nimble_port_malloc(size: usize) ?*anyopaque {
    const need = Heap.alignSize(size);
    const crit = npl.enterCritical();
    defer npl.exitCritical(crit);
    return s_heap.mallocLocked(need);
}

pub fn nimble_port_free(ptr: ?*anyopaque) void {
    if (ptr == null) return;
    const crit = npl.enterCritical();
    defer npl.exitCritical(crit);
    s_heap.freeLocked(ptr);
}

pub fn nimble_port_realloc(ptr: ?*anyopaque, size: usize) ?*anyopaque {
    if (ptr == null) return nimble_port_malloc(size);
    if (size == 0) {
        nimble_port_free(ptr);
        return null;
    }
    const need = Heap.alignSize(size);
    if (need == 0) return null;
    const crit = npl.enterCritical();
    defer npl.exitCritical(crit);
    return s_heap.reallocLocked(ptr, size);
}

test {
    @import("std").testing.refAllDecls(nimble_port_tests);
}

const nimble_port_tests = struct {
    const std = @import("std");
    const ble = @import("root.zig");

    // SPDX-License-Identifier: MIT
    // Copyright (c) 2026 Brighton Sikarskie

    const alloc = ble.port_alloc;
    const c6link = ble.hci_c6link;
    const t_npl = ble.npl;

    var mock_crit_calls: u32 = 0;

    fn mockEnterCrit() u32 {
        mock_crit_calls += 1;
        return mock_crit_calls;
    }
    fn mockExitCrit(_: u32) void {}

    var mock_c6_open: bool = true;
    var mock_bt_started: bool = false;
    var mock_bt_stop_calls: u32 = 0;
    var mock_rx_cb: ?c6link.HciRxFn = null;
    var mock_rx_ctx: ?*anyopaque = null;
    var mock_transport: ?c6link.BleTransport = null;
    var mock_sent_len: u16 = 0;
    var mock_sent_buf: [64]u8 = @splat(0);
    var mock_pushed_len: u16 = 0;
    var mock_pushed_buf: [64]u8 = @splat(0);
    var mock_poll_err: u16 = c6link.ok;
    var mock_poll_rx_frame: ?[]const u8 = null;

    fn resetMocks() void {
        mock_crit_calls = 0;
        mock_c6_open = true;
        mock_bt_started = false;
        mock_bt_stop_calls = 0;
        mock_rx_cb = null;
        mock_rx_ctx = null;
        mock_transport = null;
        mock_sent_len = 0;
        mock_pushed_len = 0;
        mock_poll_err = c6link.ok;
        mock_poll_rx_frame = null;
    }

    fn mockIsOpen(_: *const anyopaque) bool {
        return mock_c6_open;
    }
    fn mockBtStart(_: *anyopaque) u16 {
        mock_bt_started = true;
        return c6link.ok;
    }
    fn mockBtStop(_: *anyopaque) u16 {
        mock_bt_stop_calls += 1;
        mock_bt_started = false;
        return c6link.ok;
    }
    fn mockSetHciRx(_: *anyopaque, cb: ?c6link.HciRxFn, ctx: ?*anyopaque) u16 {
        mock_rx_cb = cb;
        mock_rx_ctx = ctx;
        return c6link.ok;
    }
    fn mockHciSend(_: *anyopaque, h4_pkt: ?[*]const u8, len: u16) u16 {
        const pkt = h4_pkt orelse return c6link.null_ptr;
        const n: usize = @min(len, mock_sent_buf.len);
        @memcpy(mock_sent_buf[0..n], pkt[0..n]);
        mock_sent_len = len;
        return c6link.ok;
    }
    fn mockPoll(_: *anyopaque, _: u16, stats: ?*c6link.C6LinkStats) u16 {
        if (stats) |s| s.events += 1;
        if (mock_poll_rx_frame) |frame| {
            if (mock_rx_cb) |cb| {
                cb(mock_rx_ctx, frame.ptr, @intCast(frame.len));
            }
        }
        return mock_poll_err;
    }
    fn mockBindTransport(transport: *const c6link.BleTransport) u16 {
        mock_transport = transport.*;
        return c6link.ok;
    }
    fn mockUnbindTransport() u16 {
        mock_transport = null;
        return c6link.ok;
    }
    fn mockRxPush(h4_pkt: ?[*]const u8, len: u16) u16 {
        const pkt = h4_pkt orelse return c6link.null_ptr;
        const n: usize = @min(len, mock_pushed_buf.len);
        @memcpy(mock_pushed_buf[0..n], pkt[0..n]);
        mock_pushed_len = len;
        return c6link.ok;
    }
    fn mockLogErrVal(_: [*:0]const u8, _: [*:0]const u8, _: u32) void {}

    test "nimble_port_alloc aligns, coalesces, and preserves bytes across realloc" {
        t_npl.setOps(.{
            .hw_enter_critical = mockEnterCrit,
            .hw_exit_critical = mockExitCrit,
        });
        defer t_npl.resetOps();

        var heap: alloc.Heap = .{};
        const p1 = heap.mallocLocked(alloc.Heap.alignSize(0)) orelse return error.OutOfMemory;
        const p2 = heap.mallocLocked(alloc.Heap.alignSize(13)) orelse return error.OutOfMemory;
        try std.testing.expect(@intFromPtr(p1) % alloc.align_bytes == 0);
        try std.testing.expect(@intFromPtr(p2) % alloc.align_bytes == 0);
        try std.testing.expect(@intFromPtr(p2) >= @intFromPtr(p1) + 8);

        const bytes2: [*]u8 = @ptrCast(p2);
        bytes2[0] = 0xAA;
        bytes2[1] = 0x55;
        bytes2[12] = 0xCC;

        const p2_shrunk = heap.reallocLocked(p2, 8) orelse return error.OutOfMemory;
        try std.testing.expectEqual(p2, p2_shrunk);

        heap.freeLocked(p1);
        const p2_grown = heap.reallocLocked(p2_shrunk, 128) orelse return error.OutOfMemory;
        const grown_bytes: [*]const u8 = @ptrCast(p2_grown);
        try std.testing.expectEqual(@as(u8, 0xAA), grown_bytes[0]);
        try std.testing.expectEqual(@as(u8, 0x55), grown_bytes[1]);

        heap.freeLocked(p2_grown);
        const full = heap.mallocLocked(alloc.pool_bytes) orelse return error.CoalesceFailed;
        heap.freeLocked(full);

        const c_ptr = alloc.nimble_port_malloc(24) orelse return error.OutOfMemory;
        const c_grown = alloc.nimble_port_realloc(c_ptr, 64) orelse return error.OutOfMemory;
        try std.testing.expect(alloc.nimble_port_realloc(c_grown, 0) == null);
        try std.testing.expect(mock_crit_calls >= 3);
    }

    test "ble_hci_c6link init, send, poll, and deinit lifecycle" {
        resetMocks();
        c6link.setLinkOps(.{
            .is_open = mockIsOpen,
            .bt_start = mockBtStart,
            .bt_stop = mockBtStop,
            .set_hci_rx = mockSetHciRx,
            .hci_send = mockHciSend,
            .poll = mockPoll,
        });
        defer c6link.resetLinkOps();
        c6link.setHalOps(.{
            .rx_push = mockRxPush,
            .bind_transport = mockBindTransport,
            .unbind_transport = mockUnbindTransport,
            .log_error_val = mockLogErrVal,
        });
        defer c6link.resetHalOps();

        try std.testing.expect(!c6link.ble_hci_c6link_is_bound());
        try std.testing.expectEqual(c6link.null_ptr, c6link.ble_hci_c6link_init(null));

        var dummy_link: u32 = 0x12345678;
        mock_c6_open = false;
        try std.testing.expectEqual(c6link.not_initialized, c6link.ble_hci_c6link_init(&dummy_link));
        try std.testing.expect(!c6link.ble_hci_c6link_is_bound());

        mock_c6_open = true;
        try std.testing.expectEqual(c6link.ok, c6link.ble_hci_c6link_init(&dummy_link));
        try std.testing.expect(c6link.ble_hci_c6link_is_bound());
        try std.testing.expect(mock_bt_started);
        try std.testing.expect(mock_rx_cb != null);
        const tp = mock_transport orelse return error.NotBound;

        const hci_cmd = [_]u8{ 0x01, 0x03, 0x0C, 0x00 };
        try std.testing.expectEqual(c6link.ok, tp.send.?(tp.ctx, &hci_cmd, hci_cmd.len));
        try std.testing.expectEqual(@as(u16, hci_cmd.len), mock_sent_len);
        try std.testing.expectEqualSlices(u8, &hci_cmd, mock_sent_buf[0..hci_cmd.len]);

        const hci_evt = [_]u8{ 0x04, 0x0E, 0x04, 0x01, 0x03, 0x0C, 0x00 };
        mock_poll_rx_frame = &hci_evt;
        mock_poll_err = c6link.hw_timeout;
        try std.testing.expectEqual(c6link.ok, tp.poll.?(tp.ctx));
        try std.testing.expectEqual(@as(u16, hci_evt.len), mock_pushed_len);
        try std.testing.expectEqualSlices(u8, &hci_evt, mock_pushed_buf[0..hci_evt.len]);

        try std.testing.expectEqual(c6link.ok, c6link.ble_hci_c6link_deinit());
        try std.testing.expect(!c6link.ble_hci_c6link_is_bound());
        try std.testing.expect(!mock_bt_started);
        try std.testing.expectEqual(@as(u32, 1), mock_bt_stop_calls);
    }
};
