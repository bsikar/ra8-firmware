//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Espresso HTTP/1.1 + WebSocket local Web UI & REST API server built on
//! `ra8_tcpip.http1_server` and `ra8_tcpip.websocket` (zero heap allocation).

const std = @import("std");
const tcpip = @import("ra8_tcpip");
const types = tcpip.types;
const http1 = tcpip.http1;
const http1_server = tcpip.http1_server;
const websocket = tcpip.websocket;
const transport_mod = tcpip.transport;
const state = @import("state.zig");
const html = @import("web_ui_html.zig");
const ntp_sync = @import("ntp_sync.zig");
const ota_mgr = @import("ota_manager.zig");

pub const EspressoWebServer = struct {
    net_state: *state.EspressoNetState,
    ra8_ota: ?*ota_mgr.Ra8OtaManager = null,
    c6_ota: ?*ota_mgr.C6CoprocessorOta = null,
    json_buf: [2048]u8 = @splat(0),

    pub fn handleRequest(
        self: *EspressoWebServer,
        req: *const http1_server.RequestHead,
        body: []const u8,
        w: *http1_server.ResponseWriter,
    ) types.Error!void {
        if (std.mem.eql(u8, req.path, "/")) {
            if (req.method == .HEAD) {
                try w.sendHeadOnly(.ok, "text/html; charset=utf-8", html.index_html.len, req.keep_alive, &.{});
                return;
            }
            if (req.method != .GET) {
                try w.sendJson(.method_not_allowed, "{\"error\":\"method_not_allowed\"}", req.keep_alive);
                return;
            }
            try w.sendHtml(.ok, html.index_html, req.keep_alive);
            return;
        }

        if (std.mem.eql(u8, req.path, "/ws/telemetry")) {
            if (!req.upgrade_websocket or req.ws_key == null) {
                try w.sendJson(.bad_request, "{\"error\":\"websocket_upgrade_required\"}", false);
                return;
            }
            try w.upgradeWebSocket(req.ws_key.?, null);
            return;
        }

        if (std.mem.eql(u8, req.path, "/api/status")) {
            const payload = try self.formatStatusJson();
            try w.sendJson(.ok, payload, req.keep_alive);
            return;
        }

        if (std.mem.eql(u8, req.path, "/api/profiles") or std.mem.eql(u8, req.path, "/api/profiles/export")) {
            if (req.method != .GET) {
                try w.sendJson(.method_not_allowed, "{\"error\":\"method_not_allowed\"}", req.keep_alive);
                return;
            }
            const payload = try self.formatProfilesJson();
            const extra = if (std.mem.eql(u8, req.path, "/api/profiles/export"))
                [_]http1.Header{.{ .name = "Content-Disposition", .value = "attachment; filename=\"profiles.json\"" }}
            else
                [_]http1.Header{.{ .name = "Cache-Control", .value = "no-store" }};
            try w.sendBytes(.ok, "application/json", payload, req.keep_alive, &extra);
            return;
        }

        if (std.mem.eql(u8, req.path, "/api/profiles/import")) {
            if (req.method != .POST) {
                try w.sendJson(.method_not_allowed, "{\"error\":\"method_not_allowed\"}", req.keep_alive);
                return;
            }
            if (!self.applyProfileJson(body)) {
                try w.sendJson(.unprocessable_content, "{\"error\":\"invalid_profile\"}", req.keep_alive);
                return;
            }
            try w.sendJson(.ok, "{\"ok\":true}", req.keep_alive);
            return;
        }

        if (std.mem.eql(u8, req.path, "/api/schedule")) {
            if (req.method == .GET) {
                const payload = try self.formatScheduleJson();
                try w.sendJson(.ok, payload, req.keep_alive);
                return;
            }
            if (req.method == .PUT or req.method == .POST) {
                if (!self.applyScheduleJson(body)) {
                    try w.sendJson(.unprocessable_content, "{\"error\":\"invalid_schedule\"}", req.keep_alive);
                    return;
                }
                try w.sendJson(.ok, "{\"ok\":true}", req.keep_alive);
                return;
            }
            try w.sendJson(.method_not_allowed, "{\"error\":\"method_not_allowed\"}", req.keep_alive);
            return;
        }

        if (std.mem.eql(u8, req.path, "/api/command")) {
            if (req.method != .POST) {
                try w.sendJson(.method_not_allowed, "{\"error\":\"method_not_allowed\"}", req.keep_alive);
                return;
            }
            if (!self.applyCommandJson(body)) {
                try w.sendJson(.bad_request, "{\"error\":\"invalid_command\"}", req.keep_alive);
                return;
            }
            try w.sendJson(.ok, "{\"ok\":true}", req.keep_alive);
            return;
        }

        if (std.mem.eql(u8, req.path, "/api/ota/status")) {
            const payload = try self.formatOtaStatusJson();
            try w.sendJson(.ok, payload, req.keep_alive);
            return;
        }

        if (std.mem.eql(u8, req.path, "/api/ota/ra8") and req.method == .POST) {
            const mgr = self.ra8_ota orelse {
                try w.sendJson(.service_unavailable, "{\"error\":\"ota_unavailable\"}", req.keep_alive);
                return;
            };
            const off = parseUintParam(req.queryParam("offset")) orelse 0;
            mgr.writeChunk(off, body) catch {
                try w.sendJson(.conflict, "{\"error\":\"ota_chunk_failed\"}", req.keep_alive);
                return;
            };
            try w.sendJson(.ok, "{\"ok\":true}", req.keep_alive);
            return;
        }

        if (std.mem.eql(u8, req.path, "/api/ota/c6") and req.method == .POST) {
            const c6 = self.c6_ota orelse {
                try w.sendJson(.service_unavailable, "{\"error\":\"c6_ota_unavailable\"}", req.keep_alive);
                return;
            };
            c6.sendData(body) catch {
                try w.sendJson(.conflict, "{\"error\":\"c6_chunk_failed\"}", req.keep_alive);
                return;
            };
            try w.sendJson(.ok, "{\"ok\":true}", req.keep_alive);
            return;
        }

        try w.sendJson(.not_found, "{\"error\":\"not_found\"}", req.keep_alive);
    }

    /// Encode and send one live shot telemetry JSON payload as an RFC 6455
    /// WebSocket text frame over `stream`.
    pub fn sendTelemetryWsFrame(
        self: *EspressoWebServer,
        stream: transport_mod.StreamTransport,
    ) types.Error!usize {
        const json_payload = try self.formatStatusJson();
        var frame_buf: [600]u8 = undefined;
        const n = try websocket.encodeFrame(&frame_buf, .{
            .fin = true,
            .opcode = .text,
            .masked = false,
            .payload_len = json_payload.len,
        }, json_payload);
        try stream.writeAll(frame_buf[0..n]);
        return n;
    }

    fn formatStatusJson(self: *EspressoWebServer) types.Error![]const u8 {
        const t = self.net_state.telemetry;
        var pos: usize = 0;
        const out = &self.json_buf;
        try append(out, &pos, "{\"mode\":\"");
        try append(out, &pos, t.mode.asStr());
        try append(out, &pos, "\",\"temp_c_x100\":");
        try appendI64(out, &pos, t.temp_c_x100);
        try append(out, &pos, ",\"target_c_x100\":");
        try appendI64(out, &pos, t.target_temp_c_x100);
        try append(out, &pos, ",\"pressure_mbar\":");
        try appendU64(out, &pos, t.pressure_bar_x1000);
        try append(out, &pos, ",\"flow_ml_s_x100\":");
        try appendU64(out, &pos, t.flow_ml_s_x100);
        try append(out, &pos, ",\"weight_g_x10\":");
        try appendI64(out, &pos, t.weight_g_x10);
        try append(out, &pos, ",\"shot_ms\":");
        try appendU64(out, &pos, t.shot_elapsed_ms);
        try append(out, &pos, ",\"profile\":");
        try appendU64(out, &pos, t.active_profile_id);
        try append(out, &pos, ",\"fault_flags\":");
        try appendU64(out, &pos, t.fault_flags);
        try append(out, &pos, ",\"fault\":\"");
        try append(out, &pos, state.FaultFlags.primaryCode(t.fault_flags));
        try append(out, &pos, "\",\"rtc_utc\":");
        try appendI64(out, &pos, t.rtc_epoch_utc);
        try append(out, &pos, "}");
        return out[0..pos];
    }

    fn formatProfilesJson(self: *EspressoWebServer) types.Error![]const u8 {
        var pos: usize = 0;
        const out = &self.json_buf;
        try append(out, &pos, "[");
        for (self.net_state.profiles, 0..) |p, idx| {
            if (idx > 0) try append(out, &pos, ",");
            try append(out, &pos, "{\"id\":");
            try appendU64(out, &pos, idx);
            try append(out, &pos, ",\"name\":\"");
            try append(out, &pos, p.nameSlice());
            try append(out, &pos, "\",\"temp_c_x100\":");
            try appendI64(out, &pos, p.brew_temp_c_x100);
            try append(out, &pos, ",\"pressure_mbar\":");
            try appendU64(out, &pos, p.peak_pressure_mbar);
            try append(out, &pos, ",\"preinfuse_s\":");
            try appendU64(out, &pos, p.preinfuse_s);
            try append(out, &pos, ",\"yield_g_x10\":");
            try appendU64(out, &pos, p.target_yield_g_x10);
            try append(out, &pos, ",\"time_s\":");
            try appendU64(out, &pos, p.target_time_s);
            try append(out, &pos, "}");
        }
        try append(out, &pos, "]");
        return out[0..pos];
    }

    fn formatScheduleJson(self: *EspressoWebServer) types.Error![]const u8 {
        var pos: usize = 0;
        const out = &self.json_buf;
        try append(out, &pos, "{\"vacation\":");
        try append(out, &pos, if (self.net_state.vacation_mode) "true" else "false");
        try append(out, &pos, ",\"skip_next\":");
        try append(out, &pos, if (self.net_state.skip_next_wake) "true" else "false");
        try append(out, &pos, ",\"tz\":\"");
        try append(out, &pos, self.net_state.tzSlice());
        try append(out, &pos, "\",\"days\":[");
        for (self.net_state.schedule, 0..) |d, idx| {
            if (idx > 0) try append(out, &pos, ",");
            try append(out, &pos, "{\"e\":");
            try appendU64(out, &pos, d.enabled);
            try append(out, &pos, ",\"h\":");
            try appendU64(out, &pos, d.hour);
            try append(out, &pos, ",\"m\":");
            try appendU64(out, &pos, d.minute);
            try append(out, &pos, "}");
        }
        try append(out, &pos, "]}");
        return out[0..pos];
    }

    fn formatOtaStatusJson(self: *EspressoWebServer) types.Error![]const u8 {
        var pos: usize = 0;
        const out = &self.json_buf;
        try append(out, &pos, "{\"ra8\":{\"phase\":\"");
        if (self.ra8_ota) |r| {
            try append(out, &pos, r.phase.asStr());
            try append(out, &pos, "\",\"bank\":");
            try appendU64(out, &pos, r.meta.active_bank);
            try append(out, &pos, ",\"version\":");
            try appendU64(out, &pos, r.meta.active_version);
            try append(out, &pos, ",\"pct\":");
            try appendU64(out, &pos, r.progressPct());
            try append(out, &pos, "}");
        } else {
            try append(out, &pos, "unavailable\"}");
        }
        try append(out, &pos, ",\"c6\":{\"phase\":\"");
        if (self.c6_ota) |c| {
            try append(out, &pos, c.phase.asStr());
            try append(out, &pos, "\",\"version\":");
            try appendU64(out, &pos, c.active_version);
            try append(out, &pos, "}}");
        } else {
            try append(out, &pos, "unavailable\"}}");
        }
        return out[0..pos];
    }

    fn applyProfileJson(self: *EspressoWebServer, body: []const u8) bool {
        const id_val = jsonFindInt(body, "id") orelse return false;
        if (id_val < 0 or id_val >= state.profile_count) return false;
        const idx: usize = @intCast(id_val);

        var cand = self.net_state.profiles[idx];
        if (jsonFindStr(body, "name")) |nm| {
            if (nm.len == 0 or nm.len > state.max_profile_name) return false;
            @memcpy(cand.name_buf[0..nm.len], nm);
            cand.name_len = @intCast(nm.len);
        }
        if (jsonFindInt(body, "temp_c_x100")) |v| {
            cand.brew_temp_c_x100 = @intCast(std.math.clamp(v, -100000, 100000));
        }
        if (jsonFindInt(body, "pressure_mbar")) |v| {
            if (v < 0) return false;
            cand.peak_pressure_mbar = @intCast(std.math.clamp(v, 0, 100000));
        }
        if (jsonFindInt(body, "preinfuse_s")) |v| {
            if (v < 0 or v > 65535) return false;
            cand.preinfuse_s = @intCast(v);
        }
        if (jsonFindInt(body, "yield_g_x10")) |v| {
            if (v < 0 or v > 65535) return false;
            cand.target_yield_g_x10 = @intCast(v);
        }
        if (jsonFindInt(body, "time_s")) |v| {
            if (v < 0 or v > 65535) return false;
            cand.target_time_s = @intCast(v);
        }
        if (!cand.isValid()) return false;
        self.net_state.profiles[idx] = cand;
        return true;
    }

    fn applyScheduleJson(self: *EspressoWebServer, body: []const u8) bool {
        var changed = false;
        if (jsonFindStr(body, "tz")) |tz_str| {
            _ = ntp_sync.PosixTz.parse(tz_str) catch return false;
            self.net_state.setTz(tz_str) catch return false;
            changed = true;
        }
        if (jsonFindBool(body, "vacation")) |v| {
            _ = self.net_state.enqueueCommand(.{ .set_vacation = v });
            changed = true;
        }
        if (jsonFindBool(body, "skip_next")) |v| {
            _ = self.net_state.enqueueCommand(.{ .set_skip_next_wake = v });
            changed = true;
        }
        if (jsonFindInt(body, "day")) |day_i| {
            if (day_i < 0 or day_i > 6) return false;
            const d_idx: usize = @intCast(day_i);
            var d = self.net_state.schedule[d_idx];
            if (jsonFindInt(body, "e")) |ev| {
                if (ev < 0 or ev > 1) return false;
                d.enabled = @intCast(ev);
            }
            if (jsonFindInt(body, "h")) |hv| {
                if (hv < 0 or hv > 23) return false;
                d.hour = @intCast(hv);
            }
            if (jsonFindInt(body, "m")) |mv| {
                if (mv < 0 or mv > 59) return false;
                d.minute = @intCast(mv);
            }
            if (!d.isValid()) return false;
            self.net_state.schedule[d_idx] = d;
            self.net_state.schedule_revision +%= 1;
            _ = self.net_state.enqueueCommand(.update_schedule);
            changed = true;
        }
        return changed;
    }

    fn applyCommandJson(self: *EspressoWebServer, body: []const u8) bool {
        const action = jsonFindStr(body, "action") orelse return false;
        if (std.mem.eql(u8, action, "preheat")) return self.net_state.enqueueCommand(.{ .set_power = true });
        if (std.mem.eql(u8, action, "standby")) return self.net_state.enqueueCommand(.{ .set_power = false });
        if (std.mem.eql(u8, action, "backflush")) return self.net_state.enqueueCommand(.start_backflush);
        if (std.mem.eql(u8, action, "stop_shot")) return self.net_state.enqueueCommand(.stop_shot);
        if (std.mem.eql(u8, action, "tare")) return self.net_state.enqueueCommand(.tare_scale);
        if (std.mem.eql(u8, action, "select_profile")) {
            const id = jsonFindInt(body, "id") orelse return false;
            if (id < 0 or id >= state.profile_count) return false;
            return self.net_state.enqueueCommand(.{ .select_profile = @intCast(id) });
        }
        return false;
    }
};

fn jsonFindKeyValueStart(json: []const u8, key: []const u8) ?usize {
    var needle_buf: [40]u8 = undefined;
    if (key.len + 2 > needle_buf.len) return null;
    needle_buf[0] = '"';
    @memcpy(needle_buf[1 .. 1 + key.len], key);
    needle_buf[1 + key.len] = '"';
    const needle = needle_buf[0 .. key.len + 2];

    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, json, pos, needle)) |idx| {
        var cur = idx + needle.len;
        while (cur < json.len and (json[cur] == ' ' or json[cur] == '\t')) cur += 1;
        if (cur < json.len and json[cur] == ':') {
            cur += 1;
            while (cur < json.len and (json[cur] == ' ' or json[cur] == '\t')) cur += 1;
            return cur;
        }
        pos = idx + 1;
    }
    return null;
}

fn jsonFindStr(json: []const u8, key: []const u8) ?[]const u8 {
    const start = jsonFindKeyValueStart(json, key) orelse return null;
    if (start >= json.len or json[start] != '"') return null;
    const end = std.mem.indexOfScalarPos(u8, json, start + 1, '"') orelse return null;
    return json[start + 1 .. end];
}

fn jsonFindInt(json: []const u8, key: []const u8) ?i64 {
    var cur = jsonFindKeyValueStart(json, key) orelse return null;
    if (cur >= json.len) return null;
    var neg = false;
    if (json[cur] == '-') {
        neg = true;
        cur += 1;
    }
    const start = cur;
    var acc: i64 = 0;
    while (cur < json.len and json[cur] >= '0' and json[cur] <= '9') : (cur += 1) {
        acc = std.math.mul(i64, acc, 10) catch return null;
        acc = std.math.add(i64, acc, json[cur] - '0') catch return null;
    }
    if (cur == start) return null;
    return if (neg) -acc else acc;
}

fn jsonFindBool(json: []const u8, key: []const u8) ?bool {
    const start = jsonFindKeyValueStart(json, key) orelse return null;
    if (std.mem.startsWith(u8, json[start..], "true")) return true;
    if (std.mem.startsWith(u8, json[start..], "false")) return false;
    return null;
}

fn parseUintParam(val_opt: ?[]const u8) ?u32 {
    const val = val_opt orelse return null;
    if (val.len == 0) return null;
    var acc: u32 = 0;
    for (val) |c| {
        if (c < '0' or c > '9') return null;
        acc = std.math.mul(u32, acc, 10) catch return null;
        acc = std.math.add(u32, acc, c - '0') catch return null;
    }
    return acc;
}

fn append(out: []u8, pos: *usize, s: []const u8) types.Error!void {
    if (pos.* + s.len > out.len) return error.BufferTooSmall;
    @memcpy(out[pos.* .. pos.* + s.len], s);
    pos.* += s.len;
}

fn appendU64(out: []u8, pos: *usize, value: u64) types.Error!void {
    var tmp: [24]u8 = undefined;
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

fn appendI64(out: []u8, pos: *usize, value: i64) types.Error!void {
    if (value < 0) {
        try append(out, pos, "-");
        const mag: u64 = @intCast(-value);
        try appendU64(out, pos, mag);
    } else {
        try appendU64(out, pos, @intCast(value));
    }
}

// ============================================================================
// Unit tests
// ============================================================================

test "EspressoWebServer serves SPA, imports/exports profiles, updates schedule, and streams WS telemetry" {
    const Pipe = transport_mod.MemoryPipe(4096);
    var pipe = Pipe.init(false);
    var cli = pipe.endA();
    var srv = pipe.endB();

    var st = state.EspressoNetState.init();
    st.telemetry.temp_c_x100 = 9310;
    st.telemetry.pressure_bar_x1000 = 8900;
    var web: EspressoWebServer = .{ .net_state = &st };
    var sess: http1_server.ServerSession(1024, 512, 512) = .{};

    // 1) GET / -> local SPA HTML
    _ = try cli.transport().write("GET / HTTP/1.1\r\nHost: espresso.local\r\n\r\n");
    try std.testing.expectEqual(
        http1_server.ServeOutcome.keep_alive,
        try sess.serveOne(srv.transport(), &web, EspressoWebServer.handleRequest),
    );
    var resp: [4096]u8 = undefined;
    const n1 = try cli.transport().read(&resp);
    try std.testing.expect(std.mem.indexOf(u8, resp[0..n1], "E24 Espresso M85 Console") != null);

    // 2) POST /api/profiles/import updates profile 3 ("Turbo") and rejects out-of-range temp
    const good_prof = "{\"id\":3,\"name\":\"Fast Turbo\",\"temp_c_x100\":9200,\"pressure_mbar\":6500}";
    _ = try cli.transport().write("POST /api/profiles/import HTTP/1.1\r\nHost: espresso.local\r\nContent-Length: 68\r\n\r\n" ++ good_prof);
    _ = try sess.serveOne(srv.transport(), &web, EspressoWebServer.handleRequest);
    _ = try cli.transport().read(&resp);
    try std.testing.expectEqualStrings("Fast Turbo", st.profiles[3].nameSlice());
    try std.testing.expectEqual(@as(i32, 9200), st.profiles[3].brew_temp_c_x100);

    const bad_prof = "{\"id\":3,\"temp_c_x100\":12500}";
    _ = try cli.transport().write("POST /api/profiles/import HTTP/1.1\r\nHost: espresso.local\r\nContent-Length: 28\r\n\r\n" ++ bad_prof);
    _ = try sess.serveOne(srv.transport(), &web, EspressoWebServer.handleRequest);
    const n_bad = try cli.transport().read(&resp);
    try std.testing.expect(std.mem.indexOf(u8, resp[0..n_bad], "422 Unprocessable Content") != null);

    // 3) PUT /api/schedule validates POSIX TZ and updates Monday wake time
    const sched_body = "{\"tz\":\"PST8PDT,M3.2.0,M11.1.0\",\"day\":1,\"e\":1,\"h\":7,\"m\":15}";
    _ = try cli.transport().write("PUT /api/schedule HTTP/1.1\r\nHost: espresso.local\r\nContent-Length: 58\r\n\r\n" ++ sched_body);
    _ = try sess.serveOne(srv.transport(), &web, EspressoWebServer.handleRequest);
    _ = try cli.transport().read(&resp);
    try std.testing.expectEqualStrings("PST8PDT,M3.2.0,M11.1.0", st.tzSlice());
    try std.testing.expectEqual(@as(u8, 7), st.schedule[1].hour);
    try std.testing.expectEqual(@as(u8, 15), st.schedule[1].minute);

    // 4) Upgrade /ws/telemetry and decode a live shot telemetry WebSocket frame
    _ = try cli.transport().write(
        "GET /ws/telemetry HTTP/1.1\r\nHost: espresso.local\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n",
    );
    try std.testing.expectEqual(
        http1_server.ServeOutcome.upgraded_websocket,
        try sess.serveOne(srv.transport(), &web, EspressoWebServer.handleRequest),
    );
    const n_ws = try cli.transport().read(&resp);
    try std.testing.expect((try websocket.validateServerHandshake(resp[0..n_ws], "dGhlIHNhbXBsZSBub25jZQ==")) != null);

    _ = try web.sendTelemetryWsFrame(srv.transport());
    const n_frame = try cli.transport().read(&resp);
    var ws_payload: [512]u8 = undefined;
    const dec = (try websocket.decodeFrame(resp[0..n_frame], false, &ws_payload)).?;
    try std.testing.expectEqual(websocket.Opcode.text, dec.header.opcode);
    try std.testing.expect(std.mem.indexOf(u8, ws_payload[0..dec.payload_len], "\"pressure_mbar\":8900") != null);
}
