//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compact zero-heap embedded local Web UI SPA served at `GET /` on the RA8D2
//! HTTP/1.1 server: live WebSocket shot curves, profile JSON editor/import/export,
//! 7-day wake schedule + POSIX TZ editor, and dual-chip OTA uploader.

const std = @import("std");

pub const index_html: []const u8 =
    "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\">" ++
    "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">" ++
    "<title>E24 Espresso Console</title><style>" ++
    "body{font-family:system-ui,sans-serif;background:#101216;color:#f5f7fa;margin:0;padding:16px}" ++
    ".grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:16px}" ++
    ".card{background:#1a1e26;border:1px solid #384152;border-radius:8px;padding:14px}" ++
    "h1,h2{color:#e89b48;margin:0 0 10px}button{background:#2e4a68;color:#fff;border:0;padding:8px 12px;border-radius:6px;margin:4px 4px 0 0;cursor:pointer}" ++
    "textarea,input{width:100%;box-sizing:border-box;background:#101216;color:#f5f7fa;border:1px solid #384152;padding:6px;margin-top:6px}" ++
    "canvas{width:100%;height:180px;background:#101216;border:1px solid #2c3342}" ++
    "</style></head><body><h1>E24 Espresso M85 Console</h1><div class=\"grid\">" ++
    "<div class=\"card\"><h2>Live Shot Telemetry</h2><div id=\"st\">Loading...</div>" ++
    "<canvas id=\"cv\" width=\"480\" height=\"180\"></canvas>" ++
    "<div><button onclick=\"cmd('preheat')\">Preheat</button>" ++
    "<button onclick=\"cmd('standby')\">Standby</button>" ++
    "<button onclick=\"cmd('backflush')\">Backflush</button>" ++
    "<button onclick=\"cmd('stop_shot')\">Stop</button></div></div>" ++
    "<div class=\"card\"><h2>Profiles (JSON)</h2><textarea id=\"pj\" rows=\"7\"></textarea>" ++
    "<button onclick=\"loadP()\">Reload</button><button onclick=\"impP()\">Import</button>" ++
    "<button onclick=\"expP()\">Export</button></div>" ++
    "<div class=\"card\"><h2>Wake Schedule &amp; TZ</h2><textarea id=\"sj\" rows=\"7\"></textarea>" ++
    "<button onclick=\"loadS()\">Reload</button><button onclick=\"saveS()\">Save MRAM</button></div>" ++
    "<div class=\"card\"><h2>Dual-Chip OTA (RA8D2 / ESP32-C6)</h2><div id=\"os\">-</div>" ++
    "<input type=\"file\" id=\"of\"><button onclick=\"up('ra8')\">Upload RA8D2</button>" ++
    "<button onclick=\"up('c6')\">Upload C6</button></div></div>" ++
    "<script>" ++
    "async function cmd(a){await fetch('/api/command',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:a})});}" ++
    "async function loadP(){pj.value=await (await fetch('/api/profiles')).text();}" ++
    "async function impP(){await fetch('/api/profiles/import',{method:'POST',headers:{'Content-Type':'application/json'},body:pj.value});}" ++
    "function expP(){location.href='/api/profiles/export';}" ++
    "async function loadS(){sj.value=await (await fetch('/api/schedule')).text();}" ++
    "async function saveS(){await fetch('/api/schedule',{method:'PUT',headers:{'Content-Type':'application/json'},body:sj.value});}" ++
    "async function up(t){if(!of.files[0])return;const b=await of.files[0].arrayBuffer();await fetch('/api/ota/'+t,{method:'POST',body:b});}" ++
    "const ws=new WebSocket((location.protocol==='https:'?'wss://':'ws://')+location.host+'/ws/telemetry');" ++
    "ws.onmessage=e=>{st.textContent=e.data;};loadP();loadS();" ++
    "</script></body></html>";

// ============================================================================
// Unit tests
// ============================================================================

test "embedded SPA HTML is pure 7-bit ASCII and references all required endpoints" {
    for (index_html) |b| {
        try std.testing.expect(b < 0x80);
    }
    try std.testing.expect(std.mem.indexOf(u8, index_html, "/ws/telemetry") != null);
    try std.testing.expect(std.mem.indexOf(u8, index_html, "/api/profiles/import") != null);
    try std.testing.expect(std.mem.indexOf(u8, index_html, "/api/profiles/export") != null);
    try std.testing.expect(std.mem.indexOf(u8, index_html, "/api/schedule") != null);
    try std.testing.expect(std.mem.indexOf(u8, index_html, "/api/ota/") != null);
}
