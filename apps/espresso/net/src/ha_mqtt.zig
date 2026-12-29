//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Home Assistant MQTT Auto-Discovery and command/state/fault-alert bridge
//! built on `ra8_tcpip.mqtt` (zero heap allocation, bounded scratch buffers).
//!
//! Exposes:
//! - `switch.espresso_power` (Standby <-> Preheat)
//! - `switch.espresso_vacation` (Vacation / Skip-Next-Wake toggle)
//! - `sensor.espresso_boiler_temp` (current boiler temperature C)
//! - `number.espresso_target_temp` (brew target temperature 85.0..98.0 C)
//! - `sensor.espresso_shot_state` (machine / shot state)
//! - `binary_sensor.espresso_fault` (dry-fire / RTD / pressure / over-temp)
//! plus immediate fault alert publishes on `espresso/<node>/alert`.

const std = @import("std");
const tcpip = @import("ra8_tcpip");
const mqtt = tcpip.mqtt;
const types = tcpip.types;
const transport_mod = tcpip.transport;
const state = @import("state.zig");

pub const max_node_id: usize = 24;
pub const topic_buf_cap: usize = 128;
pub const payload_buf_cap: usize = 512;

pub const DiscoveryEntity = struct {
    component: []const u8,
    object_id: []const u8,
    name: []const u8,
    state_suffix: []const u8,
    cmd_suffix: ?[]const u8 = null,
    device_class: ?[]const u8 = null,
    unit: ?[]const u8 = null,
    min_val: ?[]const u8 = null,
    max_val: ?[]const u8 = null,
    step_val: ?[]const u8 = null,
};

pub const ha_entities = [_]DiscoveryEntity{
    .{
        .component = "switch",
        .object_id = "espresso_power",
        .name = "Espresso Power",
        .state_suffix = "power/state",
        .cmd_suffix = "power/set",
    },
    .{
        .component = "switch",
        .object_id = "espresso_vacation",
        .name = "Espresso Vacation Mode",
        .state_suffix = "vacation/state",
        .cmd_suffix = "vacation/set",
    },
    .{
        .component = "sensor",
        .object_id = "espresso_boiler_temp",
        .name = "Espresso Boiler Temp",
        .state_suffix = "temp/state",
        .device_class = "temperature",
        .unit = "C",
    },
    .{
        .component = "number",
        .object_id = "espresso_target_temp",
        .name = "Espresso Target Temp",
        .state_suffix = "target_temp/state",
        .cmd_suffix = "target_temp/set",
        .device_class = "temperature",
        .unit = "C",
        .min_val = "85",
        .max_val = "98",
        .step_val = "0.5",
    },
    .{
        .component = "sensor",
        .object_id = "espresso_shot_state",
        .name = "Espresso Shot State",
        .state_suffix = "shot/state",
    },
    .{
        .component = "binary_sensor",
        .object_id = "espresso_fault",
        .name = "Espresso Safety Fault",
        .state_suffix = "fault/state",
        .device_class = "problem",
    },
};

pub const HaMqttBridge = struct {
    node_buf: [max_node_id]u8 = @splat(0),
    node_len: u8 = 0,
    client: mqtt.MqttClient = .{},
    last_fault_flags: u32 = 0,
    alerts_sent: u32 = 0,
    discovery_published: bool = false,

    pub fn init(node_id: []const u8) types.Error!HaMqttBridge {
        if (node_id.len == 0 or node_id.len > max_node_id) return error.InvalidAddress;
        for (node_id) |c| {
            const ok = std.ascii.isAlphanumeric(c) or c == '_' or c == '-';
            if (!ok) return error.InvalidAddress;
        }
        var b: HaMqttBridge = .{};
        @memcpy(b.node_buf[0..node_id.len], node_id);
        b.node_len = @intCast(node_id.len);
        return b;
    }

    pub fn nodeId(self: *const HaMqttBridge) []const u8 {
        return self.node_buf[0..self.node_len];
    }

    pub fn connect(
        self: *HaMqttBridge,
        stream: transport_mod.StreamTransport,
        username: ?[]const u8,
        password: ?[]const u8,
        now_ms: u64,
    ) types.Error!void {
        var avail_buf: [topic_buf_cap]u8 = undefined;
        const avail_topic = try self.formatBaseTopic(&avail_buf, "availability");
        try self.client.connect(stream, .{
            .version = .v3_1_1,
            .client_id = self.nodeId(),
            .clean_session = true,
            .keep_alive_s = 60,
            .username = username,
            .password = password,
            .will = .{
                .topic = avail_topic,
                .payload = "offline",
                .qos = .at_least_once,
                .retain = true,
            },
        }, now_ms);
    }

    pub fn pollAndAnnounceOnline(
        self: *HaMqttBridge,
        now_ms: u64,
        msg_out: ?*mqtt.MqttClient.ReceivedMessage,
    ) types.Error!bool {
        const was_connected = self.client.state == .connected;
        const got_msg = try self.client.poll(now_ms, msg_out);
        if (!was_connected and self.client.state == .connected) {
            var avail_buf: [topic_buf_cap]u8 = undefined;
            const avail_topic = try self.formatBaseTopic(&avail_buf, "availability");
            _ = try self.client.publish(avail_topic, "online", .at_most_once, true, now_ms);
        }
        return got_msg;
    }

    /// Publish retained Home Assistant MQTT Auto-Discovery configs for all entities.
    pub fn publishDiscovery(self: *HaMqttBridge, now_ms: u64) types.Error!usize {
        var count: usize = 0;
        var tbuf: [topic_buf_cap]u8 = undefined;
        var pbuf: [payload_buf_cap]u8 = undefined;
        for (ha_entities) |ent| {
            const topic = try formatDiscoveryTopic(&tbuf, ent.component, self.nodeId(), ent.object_id);
            const payload = try formatDiscoveryPayload(&pbuf, self.nodeId(), ent);
            _ = try self.client.publish(topic, payload, .at_most_once, true, now_ms);
            count += 1;
        }
        self.discovery_published = true;
        return count;
    }

    /// Subscribe to inbound Home Assistant command topics.
    pub fn subscribeCommands(self: *HaMqttBridge, now_ms: u64) types.Error!void {
        var tbuf: [topic_buf_cap]u8 = undefined;
        const suffixes = [_][]const u8{
            "power/set",
            "vacation/set",
            "skip_next/set",
            "target_temp/set",
            "profile/set",
        };
        for (suffixes) |suf| {
            const topic = try self.formatBaseTopic(&tbuf, suf);
            _ = try self.client.subscribe(topic, .at_most_once, now_ms);
        }
    }

    /// Publish all entity states and emit an immediate alert if a new fault latches.
    pub fn publishState(
        self: *HaMqttBridge,
        st: *const state.EspressoNetState,
        now_ms: u64,
    ) types.Error!void {
        var tbuf: [topic_buf_cap]u8 = undefined;
        var pbuf: [128]u8 = undefined;

        _ = try self.client.publish(
            try self.formatBaseTopic(&tbuf, "power/state"),
            if (st.telemetry.mode.isPoweredOn()) "ON" else "OFF",
            .at_most_once,
            true,
            now_ms,
        );
        _ = try self.client.publish(
            try self.formatBaseTopic(&tbuf, "vacation/state"),
            if (st.vacation_mode) "ON" else "OFF",
            .at_most_once,
            true,
            now_ms,
        );
        _ = try self.client.publish(
            try self.formatBaseTopic(&tbuf, "temp/state"),
            formatFixed2(&pbuf, st.telemetry.temp_c_x100),
            .at_most_once,
            false,
            now_ms,
        );
        _ = try self.client.publish(
            try self.formatBaseTopic(&tbuf, "target_temp/state"),
            formatFixed2(&pbuf, st.telemetry.target_temp_c_x100),
            .at_most_once,
            true,
            now_ms,
        );
        _ = try self.client.publish(
            try self.formatBaseTopic(&tbuf, "shot/state"),
            st.telemetry.mode.asStr(),
            .at_most_once,
            false,
            now_ms,
        );
        const has_fault = state.FaultFlags.hasFatal(st.telemetry.fault_flags);
        _ = try self.client.publish(
            try self.formatBaseTopic(&tbuf, "fault/state"),
            if (has_fault) "ON" else "OFF",
            .at_most_once,
            true,
            now_ms,
        );

        // Push immediate fault alert on rising edge of any fatal fault bit.
        const new_faults = (st.telemetry.fault_flags & ~self.last_fault_flags) & state.FaultFlags.fatal_mask;
        if (new_faults != 0) {
            var abuf: [160]u8 = undefined;
            const alert_json = try formatAlertPayload(&abuf, st.telemetry.fault_flags);
            _ = try self.client.publish(
                try self.formatBaseTopic(&tbuf, "alert"),
                alert_json,
                .at_most_once,
                false,
                now_ms,
            );
            self.alerts_sent +%= 1;
        }
        self.last_fault_flags = st.telemetry.fault_flags;
    }

    /// Parse an inbound Home Assistant MQTT command topic + payload and enqueue
    /// the validated machine command on `st`.
    pub fn handleIncoming(
        self: *const HaMqttBridge,
        topic: []const u8,
        payload: []const u8,
        st: *state.EspressoNetState,
    ) bool {
        var prefix_buf: [topic_buf_cap]u8 = undefined;
        const prefix = formatPrefix(&prefix_buf, self.nodeId()) catch return false;
        if (!std.mem.startsWith(u8, topic, prefix)) return false;
        const sub = topic[prefix.len..];
        const trimmed = std.mem.trim(u8, payload, " \t\r\n");

        if (std.mem.eql(u8, sub, "power/set")) {
            if (eqlAsciiIgnoreCase(trimmed, "ON")) return st.enqueueCommand(.{ .set_power = true });
            if (eqlAsciiIgnoreCase(trimmed, "OFF")) return st.enqueueCommand(.{ .set_power = false });
            return false;
        }
        if (std.mem.eql(u8, sub, "vacation/set")) {
            if (eqlAsciiIgnoreCase(trimmed, "ON")) return st.enqueueCommand(.{ .set_vacation = true });
            if (eqlAsciiIgnoreCase(trimmed, "OFF")) return st.enqueueCommand(.{ .set_vacation = false });
            return false;
        }
        if (std.mem.eql(u8, sub, "skip_next/set")) {
            if (eqlAsciiIgnoreCase(trimmed, "ON")) return st.enqueueCommand(.{ .set_skip_next_wake = true });
            if (eqlAsciiIgnoreCase(trimmed, "OFF")) return st.enqueueCommand(.{ .set_skip_next_wake = false });
            return false;
        }
        if (std.mem.eql(u8, sub, "target_temp/set")) {
            const temp_x100 = parseTempCx100(trimmed) orelse return false;
            if (temp_x100 < state.min_brew_temp_c_x100 or temp_x100 > state.max_brew_temp_c_x100) {
                return false;
            }
            return st.enqueueCommand(.{ .set_target_temp_c_x100 = temp_x100 });
        }
        if (std.mem.eql(u8, sub, "profile/set")) {
            if (trimmed.len == 1 and trimmed[0] >= '0' and trimmed[0] <= '3') {
                return st.enqueueCommand(.{ .select_profile = trimmed[0] - '0' });
            }
            return false;
        }
        return false;
    }

    pub fn formatBaseTopic(self: *const HaMqttBridge, out: []u8, suffix: []const u8) types.Error![]const u8 {
        var pos: usize = 0;
        try append(out, &pos, "espresso/");
        try append(out, &pos, self.nodeId());
        try append(out, &pos, "/");
        try append(out, &pos, suffix);
        return out[0..pos];
    }
};

fn formatPrefix(out: []u8, node_id: []const u8) types.Error![]const u8 {
    var pos: usize = 0;
    try append(out, &pos, "espresso/");
    try append(out, &pos, node_id);
    try append(out, &pos, "/");
    return out[0..pos];
}

pub fn formatDiscoveryTopic(
    out: []u8,
    component: []const u8,
    node_id: []const u8,
    object_id: []const u8,
) types.Error![]const u8 {
    var pos: usize = 0;
    try append(out, &pos, "homeassistant/");
    try append(out, &pos, component);
    try append(out, &pos, "/");
    try append(out, &pos, node_id);
    try append(out, &pos, "/");
    try append(out, &pos, object_id);
    try append(out, &pos, "/config");
    return out[0..pos];
}

pub fn formatDiscoveryPayload(
    out: []u8,
    node_id: []const u8,
    ent: DiscoveryEntity,
) types.Error![]const u8 {
    var pos: usize = 0;
    try append(out, &pos, "{\"name\":\"");
    try append(out, &pos, ent.name);
    try append(out, &pos, "\",\"uniq_id\":\"");
    try append(out, &pos, node_id);
    try append(out, &pos, "_");
    try append(out, &pos, ent.object_id);
    try append(out, &pos, "\",\"stat_t\":\"espresso/");
    try append(out, &pos, node_id);
    try append(out, &pos, "/");
    try append(out, &pos, ent.state_suffix);
    try append(out, &pos, "\",\"avty_t\":\"espresso/");
    try append(out, &pos, node_id);
    try append(out, &pos, "/availability\"");
    if (ent.cmd_suffix) |cs| {
        try append(out, &pos, ",\"cmd_t\":\"espresso/");
        try append(out, &pos, node_id);
        try append(out, &pos, "/");
        try append(out, &pos, cs);
        try append(out, &pos, "\"");
    }
    if (ent.device_class) |dc| {
        try append(out, &pos, ",\"dev_cla\":\"");
        try append(out, &pos, dc);
        try append(out, &pos, "\"");
    }
    if (ent.unit) |u| {
        try append(out, &pos, ",\"unit_of_meas\":\"");
        try append(out, &pos, u);
        try append(out, &pos, "\"");
    }
    if (ent.min_val) |mn| {
        try append(out, &pos, ",\"min\":");
        try append(out, &pos, mn);
    }
    if (ent.max_val) |mx| {
        try append(out, &pos, ",\"max\":");
        try append(out, &pos, mx);
    }
    if (ent.step_val) |st_v| {
        try append(out, &pos, ",\"step\":");
        try append(out, &pos, st_v);
    }
    try append(out, &pos, ",\"dev\":{\"ids\":[\"");
    try append(out, &pos, node_id);
    try append(out, &pos, "\"],\"name\":\"E24 Espresso\",\"mf\":\"RA8D2\",\"mdl\":\"E24-SIN035R\"}}");
    return out[0..pos];
}

fn formatAlertPayload(out: []u8, fault_flags: u32) types.Error![]const u8 {
    var pos: usize = 0;
    try append(out, &pos, "{\"fault\":\"");
    try append(out, &pos, state.FaultFlags.primaryCode(fault_flags));
    try append(out, &pos, "\",\"flags\":");
    try appendDecimalU32(out, &pos, fault_flags);
    try append(out, &pos, "}");
    return out[0..pos];
}

fn formatFixed2(buf: *[128]u8, val_x100: i32) []const u8 {
    var pos: usize = 0;
    var v = val_x100;
    if (v < 0) {
        buf[pos] = '-';
        pos += 1;
        v = -v;
    }
    const whole: u32 = @intCast(@divTrunc(v, 100));
    const frac: u32 = @intCast(@mod(v, 100));
    appendDecimalU32(buf, &pos, whole) catch {};
    buf[pos] = '.';
    pos += 1;
    buf[pos] = @intCast('0' + (frac / 10));
    buf[pos + 1] = @intCast('0' + (frac % 10));
    pos += 2;
    return buf[0..pos];
}

fn parseTempCx100(s: []const u8) ?i32 {
    if (s.len == 0) return null;
    var pos: usize = 0;
    var whole: i32 = 0;
    var digits: usize = 0;
    while (pos < s.len and s[pos] >= '0' and s[pos] <= '9') : (pos += 1) {
        whole = whole * 10 + (s[pos] - '0');
        digits += 1;
        if (digits > 3) return null;
    }
    if (digits == 0) return null;
    var frac: i32 = 0;
    if (pos < s.len) {
        if (s[pos] != '.') return null;
        pos += 1;
        var fdigits: usize = 0;
        var mult: i32 = 10;
        while (pos < s.len and s[pos] >= '0' and s[pos] <= '9') : (pos += 1) {
            if (mult > 0) {
                frac += @as(i32, s[pos] - '0') * mult;
                mult = @divTrunc(mult, 10);
            }
            fdigits += 1;
        }
        if (fdigits == 0 or pos != s.len) return null;
    }
    return whole * 100 + frac;
}

fn eqlAsciiIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn append(out: []u8, pos: *usize, s: []const u8) types.Error!void {
    if (pos.* + s.len > out.len) return error.BufferTooSmall;
    @memcpy(out[pos.* .. pos.* + s.len], s);
    pos.* += s.len;
}

fn appendDecimalU32(out: []u8, pos: *usize, value: u32) types.Error!void {
    var tmp: [16]u8 = undefined;
    var v = value;
    var idx: usize = tmp.len;
    if (v == 0) {
        idx -= 1;
        tmp[idx] = '0';
    } else {
        while (v > 0) {
            idx -= 1;
            tmp[idx] = @intCast('0' + (v % 10));
            v /= 10;
        }
    }
    try append(out, pos, tmp[idx..]);
}

// ============================================================================
// Unit tests
// ============================================================================

test "HaMqttBridge connects over MemoryPipe, publishes 6 HA discovery configs, and pushes dry-fire alert" {
    const Pipe = transport_mod.MemoryPipe(4096);
    var pipe = Pipe.init(false);
    var cli_end = pipe.endA();
    var brk_end = pipe.endB();

    // Pre-enqueue MQTT 3.1.1 CONNACK (session_present=0, rc=0) from mock broker.
    const connack = [_]u8{ 0x20, 0x02, 0x00, 0x00 };
    _ = try brk_end.transport().write(&connack);

    var bridge = try HaMqttBridge.init("e24_kitchen");
    try bridge.connect(cli_end.transport(), "espresso", "secret", 1000);
    _ = try bridge.pollAndAnnounceOnline(1050, null);
    try std.testing.expectEqual(mqtt.MqttClient.State.connected, bridge.client.state);

    const n_ent = try bridge.publishDiscovery(1100);
    try std.testing.expectEqual(@as(usize, 6), n_ent);
    try std.testing.expect(bridge.discovery_published);

    // Drain broker side to verify CONNECT + availability + 6 retained HA discovery topics.
    var wire: [4096]u8 = undefined;
    const wire_len = try brk_end.transport().read(&wire);
    const wire_slice = wire[0..wire_len];
    try std.testing.expect(std.mem.indexOf(u8, wire_slice, "homeassistant/switch/e24_kitchen/espresso_power/config") != null);
    try std.testing.expect(std.mem.indexOf(u8, wire_slice, "homeassistant/binary_sensor/e24_kitchen/espresso_fault/config") != null);
    try std.testing.expect(std.mem.indexOf(u8, wire_slice, "espresso/e24_kitchen/availability") != null);

    // Trigger dry-fire fault and verify immediate alert publish on rising edge only.
    var st = state.EspressoNetState.init();
    st.telemetry.temp_c_x100 = 9325;
    st.telemetry.fault_flags = state.FaultFlags.dry_fire_dt_dt;
    try bridge.publishState(&st, 2000);
    try std.testing.expectEqual(@as(u32, 1), bridge.alerts_sent);

    const wire2_len = try brk_end.transport().read(&wire);
    try std.testing.expect(std.mem.indexOf(u8, wire[0..wire2_len], "\"fault\":\"dry_fire\"") != null);

    // Subsequent publish with same fault does not spam duplicate alerts.
    try bridge.publishState(&st, 3000);
    try std.testing.expectEqual(@as(u32, 1), bridge.alerts_sent);
}

test "HaMqttBridge parses HA remote preheat, vacation, and target temp commands safely" {
    const bridge = try HaMqttBridge.init("e24_kitchen");
    var st = state.EspressoNetState.init();

    try std.testing.expect(bridge.handleIncoming("espresso/e24_kitchen/power/set", "ON", &st));
    try std.testing.expectEqual(state.MachineMode.preheat, st.telemetry.mode);

    try std.testing.expect(bridge.handleIncoming("espresso/e24_kitchen/vacation/set", "ON", &st));
    try std.testing.expect(st.vacation_mode);

    try std.testing.expect(bridge.handleIncoming("espresso/e24_kitchen/target_temp/set", "93.5", &st));
    try std.testing.expectEqual(@as(i32, 9350), st.telemetry.target_temp_c_x100);

    // Out-of-range temperature (120 C) is rejected cleanly.
    try std.testing.expect(!bridge.handleIncoming("espresso/e24_kitchen/target_temp/set", "120.0", &st));
    try std.testing.expectEqual(@as(i32, 9350), st.telemetry.target_temp_c_x100);
}
