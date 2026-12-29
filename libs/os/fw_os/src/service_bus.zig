//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed zero-heap publish/subscribe service event bus.

const types = @import("types.zig");
const settings_mod = @import("settings.zig");
const services_mod = @import("services.zig");

const Error = types.Error;

pub const Topic = enum(u8) {
    power = 0,
    thermal = 1,
    audio = 2,
    storage = 3,
    sync = 4,
    ota = 5,
    settings = 6,
    lifecycle = 7,
    frontlight = 8,
};

pub const TopicMask = struct {
    bits: u16 = 0,

    pub const all: TopicMask = .{ .bits = 0xFFFF };
    pub const none: TopicMask = .{ .bits = 0 };

    pub fn of(topic: Topic) TopicMask {
        return .{ .bits = @as(u16, 1) << @intCast(@backingInt(topic)) };
    }

    pub fn with(self: TopicMask, topic: Topic) TopicMask {
        return .{ .bits = self.bits | (@as(u16, 1) << @intCast(@backingInt(topic))) };
    }

    pub fn matches(self: TopicMask, topic: Topic) bool {
        return (self.bits & (@as(u16, 1) << @intCast(@backingInt(topic)))) != 0;
    }
};

pub const ServiceEvent = union(enum) {
    power_changed: services_mod.PowerStatus,
    thermal_changed: services_mod.ThermalStatus,
    audio_changed: services_mod.AudioStatus,
    storage_changed: services_mod.StorageStatus,
    sync_progress: services_mod.SyncStatus,
    ota_changed: services_mod.OtaStatus,
    setting_changed: settings_mod.SettingKey,
    app_launched: []const u8,
    app_suspended: []const u8,
    app_resumed: []const u8,
    frontlight_changed: types.FrontlightState,

    pub fn topic(self: ServiceEvent) Topic {
        return switch (self) {
            .power_changed => .power,
            .thermal_changed => .thermal,
            .audio_changed => .audio,
            .storage_changed => .storage,
            .sync_progress => .sync,
            .ota_changed => .ota,
            .setting_changed => .settings,
            .app_launched, .app_suspended, .app_resumed => .lifecycle,
            .frontlight_changed => .frontlight,
        };
    }
};

pub const SubscriberFn = *const fn (ctx: *anyopaque, event: ServiceEvent) void;

pub const SubHandle = struct {
    slot: u8,
    generation: u16,
};

const Subscriber = struct {
    active: bool = false,
    generation: u16 = 0,
    mask: TopicMask = TopicMask.none,
    ctx: *anyopaque = undefined,
    callback: SubscriberFn = undefined,
};

/// Fixed-capacity FIFO event bus with typed topic filtering (zero heap).
pub const ServiceBus = struct {
    queue: [types.BUS_QUEUE_CAPACITY]ServiceEvent = undefined,
    head: usize = 0,
    tail: usize = 0,
    count: usize = 0,
    dropped_count: u32 = 0,
    subscribers: [types.MAX_SUBSCRIBERS]Subscriber = @splat(.{}),

    pub fn init() ServiceBus {
        return .{};
    }

    pub fn pendingCount(self: *const ServiceBus) usize {
        return self.count;
    }

    pub fn subscribe(
        self: *ServiceBus,
        mask: TopicMask,
        ctx: *anyopaque,
        callback: SubscriberFn,
    ) Error!SubHandle {
        for (&self.subscribers, 0..) |*sub, idx| {
            if (!sub.active) {
                sub.active = true;
                sub.generation +%= 1;
                sub.mask = mask;
                sub.ctx = ctx;
                sub.callback = callback;
                return .{ .slot = @intCast(idx), .generation = sub.generation };
            }
        }
        return Error.SubscriberTableFull;
    }

    pub fn unsubscribe(self: *ServiceBus, handle: SubHandle) void {
        if (handle.slot >= self.subscribers.len) return;
        const sub = &self.subscribers[handle.slot];
        if (sub.active and sub.generation == handle.generation) {
            sub.active = false;
        }
    }

    /// Enqueue an event. Returns `false` and increments `dropped_count` if full.
    pub fn publish(self: *ServiceBus, event: ServiceEvent) bool {
        if (self.count >= self.queue.len) {
            self.dropped_count += 1;
            return false;
        }
        self.queue[self.tail] = event;
        self.tail = (self.tail + 1) % self.queue.len;
        self.count += 1;
        return true;
    }

    /// Pop the next pending event without invoking subscribers.
    pub fn pop(self: *ServiceBus) ?ServiceEvent {
        if (self.count == 0) return null;
        const ev = self.queue[self.head];
        self.head = (self.head + 1) % self.queue.len;
        self.count -= 1;
        return ev;
    }

    /// Dispatch a single event to all matching active subscribers.
    pub fn dispatchOne(self: *ServiceBus, event: ServiceEvent) void {
        const t = event.topic();
        for (self.subscribers) |sub| {
            if (sub.active and sub.mask.matches(t)) {
                sub.callback(sub.ctx, event);
            }
        }
    }

    /// Drain all currently queued events (bounded to prevent infinite re-publish loops).
    pub fn drain(self: *ServiceBus) u16 {
        var dispatched: u16 = 0;
        var budget: usize = self.count;
        while (budget > 0) : (budget -= 1) {
            const ev = self.pop() orelse break;
            self.dispatchOne(ev);
            dispatched += 1;
        }
        return dispatched;
    }
};

test "ServiceBus topic filtering, unsubscribe generation safety, and overflow accounting" {
    const Counter = struct {
        power_events: u32 = 0,
        audio_events: u32 = 0,

        fn onEvent(raw: *anyopaque, ev: os.ServiceEvent) void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            switch (ev) {
                .power_changed => self.power_events += 1,
                .audio_changed => self.audio_events += 1,
                else => {},
            }
        }
    };

    var bus = os.ServiceBus.init();
    var c1 = Counter{};
    var c2 = Counter{};

    const h1 = try bus.subscribe(os.TopicMask.of(.power), @ptrCast(&c1), Counter.onEvent);
    const h2 = try bus.subscribe(os.TopicMask.of(.power).with(.audio), @ptrCast(&c2), Counter.onEvent);

    try testing.expect(bus.publish(.{ .power_changed = .{ .battery_pct = 77 } }));
    try testing.expect(bus.publish(.{ .audio_changed = .{ .state = .playing } }));
    try testing.expectEqual(@as(u16, 2), bus.drain());

    try testing.expectEqual(@as(u32, 1), c1.power_events);
    try testing.expectEqual(@as(u32, 0), c1.audio_events);
    try testing.expectEqual(@as(u32, 1), c2.power_events);
    try testing.expectEqual(@as(u32, 1), c2.audio_events);

    bus.unsubscribe(h1);
    try testing.expect(bus.publish(.{ .power_changed = .{ .battery_pct = 76 } }));
    _ = bus.drain();
    try testing.expectEqual(@as(u32, 1), c1.power_events);
    try testing.expectEqual(@as(u32, 2), c2.power_events);
    bus.unsubscribe(h2);

    // Fill queue past capacity and verify clean drop accounting.
    var i: usize = 0;
    while (i < os.BUS_QUEUE_CAPACITY) : (i += 1) {
        try testing.expect(bus.publish(.{ .setting_changed = .frontlight_warm }));
    }
    try testing.expect(!bus.publish(.{ .setting_changed = .frontlight_cool }));
    try testing.expectEqual(@as(u32, 1), bus.dropped_count);
    try testing.expectEqual(@as(u16, os.BUS_QUEUE_CAPACITY), bus.drain());
}

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os.zig");
