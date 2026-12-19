//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic in-memory virtual Ethernet switch for host loopback and
//! fault-injection testing (packet drop, duplication, reordering, latency).
//! Zero heap allocation; connects up to 4 virtual `Stack` ports.

const std = @import("std");
const types = @import("types.zig");
const eth_arp = @import("eth_arp.zig");

pub const FaultProfile = struct {
    /// Drop every Nth frame sent across the wire (0 = disabled).
    drop_every_n: u32 = 0,
    /// Deterministic PRNG drop rate in parts-per-million (e.g. 50_000 = 5%).
    loss_ppm: u32 = 0,
    /// Duplicate every Nth non-dropped frame (0 = disabled).
    dup_every_n: u32 = 0,
    /// Swap delivery order of adjacent pairs when true.
    reorder_pairs: bool = false,
    /// Simulated one-way wire latency in milliseconds.
    latency_ms: u64 = 0,
    /// Deterministic PRNG latency jitter in [0, jitter_ms] milliseconds.
    jitter_ms: u64 = 0,
    /// Silent L3 MTU blackhole threshold in bytes (0 = disabled).
    mtu_blackhole_bytes: u16 = 0,
    /// Deterministic PRNG seed for repeatable torture runs.
    prng_seed: u64 = 0x5241_3854_4350_4950,
};

/// Fixed-capacity virtual Ethernet switch connecting up to `max_ports` nodes.
pub const VirtualSwitch = struct {
    pub const max_ports: usize = 4;
    pub const queue_depth: usize = 32;

    const WireFrame = struct {
        in_use: bool = false,
        deliver_at_ms: u64 = 0,
        len: u16 = 0,
        data: [types.ethernet_frame_max]u8 = @splat(0),
    };

    const PortQueue = struct {
        active: bool = false,
        link_up: bool = true,
        mac: types.MacAddr = types.MacAddr.zero,
        frames: [queue_depth]WireFrame = @splat(.{}),
        count: usize = 0,
    };

    ports: [max_ports]PortQueue = @splat(.{}),
    faults: FaultProfile = .{},
    now_ms: u64 = 0,
    tx_counter: u32 = 0,
    prng_state: u64 = 0x5241_3854_4350_4950,
    dropped_frames: u64 = 0,
    mtu_blackhole_drops: u64 = 0,
    delivered_frames: u64 = 0,
    duplicated_frames: u64 = 0,
    reordered_frames: u64 = 0,

    pub fn init(faults: FaultProfile) VirtualSwitch {
        return .{
            .faults = faults,
            .prng_state = if (faults.prng_seed == 0) 0x5241_3854_4350_4950 else faults.prng_seed,
        };
    }

    fn nextRand(self: *VirtualSwitch) u64 {
        var x = self.prng_state;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.prng_state = x;
        return x *% 0x2545_f491_4f6c_dd1d;
    }

    pub fn attachPort(self: *VirtualSwitch, port_idx: usize, mac: types.MacAddr) VirtualPort {
        std.debug.assert(port_idx < max_ports);
        self.ports[port_idx] = .{
            .active = true,
            .link_up = true,
            .mac = mac,
        };
        return .{
            .sw = self,
            .port_idx = port_idx,
        };
    }

    pub fn setLinkUp(self: *VirtualSwitch, port_idx: usize, up: bool) void {
        std.debug.assert(port_idx < max_ports);
        self.ports[port_idx].link_up = up;
    }

    pub fn setNow(self: *VirtualSwitch, now_ms: u64) void {
        self.now_ms = now_ms;
    }

    fn transmit(self: *VirtualSwitch, src_port: usize, frame: []const u8) types.Error!void {
        if (!self.ports[src_port].link_up) return error.LinkDown;
        if (frame.len < types.ethernet_header_len or frame.len > types.ethernet_frame_max) {
            return error.MessageTooLarge;
        }

        self.tx_counter +%= 1;
        if (self.faults.mtu_blackhole_bytes != 0 and
            frame.len > types.ethernet_header_len + @as(usize, self.faults.mtu_blackhole_bytes))
        {
            self.dropped_frames += 1;
            self.mtu_blackhole_drops += 1;
            return;
        }
        if (self.faults.drop_every_n != 0 and (self.tx_counter % self.faults.drop_every_n) == 0) {
            self.dropped_frames += 1;
            return;
        }
        if (self.faults.loss_ppm != 0 and (self.nextRand() % 1_000_000) < self.faults.loss_ppm) {
            self.dropped_frames += 1;
            return;
        }

        const parsed = eth_arp.parseEth(frame) catch return error.MalformedPacket;
        const extra_jitter: u64 = if (self.faults.jitter_ms != 0) self.nextRand() % (self.faults.jitter_ms + 1) else 0;
        const deliver_at = self.now_ms + self.faults.latency_ms + extra_jitter;
        const do_dup = self.faults.dup_every_n != 0 and (self.tx_counter % self.faults.dup_every_n) == 0;

        for (&self.ports, 0..) |*port, dst_idx| {
            if (!port.active or !port.link_up or dst_idx == src_port) continue;
            if (!parsed.header.dst.isBroadcast() and !parsed.header.dst.isMulticast() and !parsed.header.dst.eql(port.mac)) continue;

            self.enqueueToPort(port, frame, deliver_at);
            if (do_dup) {
                self.enqueueToPort(port, frame, deliver_at);
                self.duplicated_frames += 1;
            }
        }
    }

    fn enqueueToPort(self: *VirtualSwitch, port: *PortQueue, frame: []const u8, deliver_at: u64) void {
        if (port.count >= queue_depth) {
            self.dropped_frames += 1;
            return;
        }
        const idx = port.count;
        port.frames[idx].in_use = true;
        port.frames[idx].deliver_at_ms = deliver_at;
        port.frames[idx].len = @intCast(frame.len);
        @memcpy(port.frames[idx].data[0..frame.len], frame);
        port.count += 1;
        self.delivered_frames += 1;

        if (self.faults.reorder_pairs and port.count >= 2 and (port.count % 2) == 0) {
            const tmp = port.frames[port.count - 2];
            port.frames[port.count - 2] = port.frames[port.count - 1];
            port.frames[port.count - 1] = tmp;
            self.reordered_frames += 1;
        }
    }

    fn receive(self: *VirtualSwitch, dst_port: usize, out_buf: []u8) types.Error!?usize {
        const port = &self.ports[dst_port];
        if (!port.link_up) return error.LinkDown;

        for (0..port.count) |i| {
            if (!port.frames[i].in_use) continue;
            if (self.now_ms < port.frames[i].deliver_at_ms) continue;

            const n: usize = port.frames[i].len;
            if (out_buf.len < n) return error.BufferTooSmall;
            @memcpy(out_buf[0..n], port.frames[i].data[0..n]);

            // Compact queue preserving order of remaining frames.
            var j = i;
            while (j + 1 < port.count) : (j += 1) {
                port.frames[j] = port.frames[j + 1];
            }
            port.count -= 1;
            port.frames[port.count].in_use = false;
            return n;
        }
        return null;
    }
};

/// Handle implementing `LinkDevice` for one attached port on a `VirtualSwitch`.
pub const VirtualPort = struct {
    sw: *VirtualSwitch,
    port_idx: usize,

    pub fn linkDevice(self: *VirtualPort) types.LinkDevice {
        return .{
            .ctx = self,
            .vtable = &vtable,
        };
    }

    const vtable: types.LinkDevice.VTable = .{
        .sendFrame = sendFrameImpl,
        .recvFrame = recvFrameImpl,
        .linkUp = linkUpImpl,
        .macAddr = macAddrImpl,
    };

    fn sendFrameImpl(ctx: *anyopaque, frame: []const u8) types.Error!void {
        const self: *VirtualPort = @ptrCast(@alignCast(ctx));
        return self.sw.transmit(self.port_idx, frame);
    }

    fn recvFrameImpl(ctx: *anyopaque, out_buf: []u8) types.Error!?usize {
        const self: *VirtualPort = @ptrCast(@alignCast(ctx));
        return self.sw.receive(self.port_idx, out_buf);
    }

    fn linkUpImpl(ctx: *anyopaque) bool {
        const self: *VirtualPort = @ptrCast(@alignCast(ctx));
        return self.sw.ports[self.port_idx].link_up;
    }

    fn macAddrImpl(ctx: *anyopaque) types.MacAddr {
        const self: *VirtualPort = @ptrCast(@alignCast(ctx));
        return self.sw.ports[self.port_idx].mac;
    }
};
