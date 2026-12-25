//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const comms = @import("fw_drv_comms");

test "Esp32C6 power-up reset sequencing, scan RSSI sorting, connect, RSSI poll, and DTIM sleep" {
    var link = comms.bus.MockLinkTransport{};
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    var wifi = comms.Esp32C6.init(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
    });

    // Queue responses for powerUp (AT, ATE0, AT+CWMODE=1).
    link.queueRx("OK\r\n");
    // Step-by-step: MockLinkTransport reads sequentially, so test each command cleanly.
    link.clearRx();
    link.max_read_chunk = 4; // small chunks force incremental parser assembly
    link.queueRx("OK\r\nOK\r\nOK\r\n");
    try wifi.powerUp();
    try testing.expectEqual(comms.WifiState.ready, wifi.state);
    try testing.expect(pwr.high and rst.high);
    try testing.expect(clk.slept_ms >= 75);

    // Scan returns unsorted +CWLAP lines -> driver sorts strongest RSSI first!
    link.clearRx();
    link.max_read_chunk = 64;
    link.queueRx(
        "+CWLAP:(3,\"WeakNet\",-82,\"00:11:22:33:44:55\",6)\r\n" ++
            "+CWLAP:(6,\"StudioWPA3\",-44,\"00:11:22:33:44:66\",1)\r\n" ++
            "+CWLAP:(0,\"CoffeeOpen\",-68,\"00:11:22:33:44:77\",11)\r\n" ++
            "\r\nOK\r\n",
    );
    var scan_buf: [8]comms.ScanEntry = undefined;
    const nets = try wifi.scanNetworks(&scan_buf);
    try testing.expectEqual(@as(usize, 3), nets.len);
    try testing.expectEqualStrings("StudioWPA3", nets[0].ssid());
    try testing.expectEqual(@as(i8, -44), nets[0].rssi_dbm);
    try testing.expectEqual(comms.SecurityMode.wpa3_sae, nets[0].security);
    try testing.expectEqualStrings("CoffeeOpen", nets[1].ssid());
    try testing.expectEqualStrings("WeakNet", nets[2].ssid());

    // Connect, poll RSSI, switch to modem DTIM3 sleep, disconnect.
    link.clearRx();
    link.queueRx("WIFI CONNECTED\r\nOK\r\n");
    try wifi.connect("StudioWPA3", "correcthorse123", .wpa3_sae);
    try testing.expectEqual(comms.WifiState.connected, wifi.state);
    try testing.expectEqualStrings("StudioWPA3", wifi.connectedSsid());

    link.clearRx();
    link.queueRx("+CWJAP:\"StudioWPA3\",\"00:11:22:33:44:66\",1,-47\r\n\r\nOK\r\n");
    try testing.expectEqual(@as(i8, -47), try wifi.pollRssi());

    link.clearRx();
    link.queueRx("OK\r\n");
    try wifi.setPowerSave(.modem_dtim3);
    try testing.expectEqual(comms.PowerSaveMode.modem_dtim3, wifi.power_save);

    link.clearRx();
    link.queueRx("OK\r\n");
    try wifi.disconnect();
    try testing.expectEqual(comms.WifiState.ready, wifi.state);

    wifi.powerDown();
    try testing.expectEqual(comms.WifiState.off, wifi.state);
    try testing.expect(!pwr.high and !rst.high);
}

test "Esp32C6 enforces strict WPA2/WPA3 credential validation and blocks AT injection" {
    try comms.Esp32C6.validateCredentials("ValidNet", "12345678", .wpa2_psk);
    try comms.Esp32C6.validateCredentials("OpenCafe", "", .open);

    // WPA2 passphrase < 8 chars or > 63 chars rejected.
    try testing.expectError(comms.WifiError.InvalidPassphrase, comms.Esp32C6.validateCredentials("Net", "short", .wpa2_psk));
    const long_pw: [64]u8 = @splat('a');
    try testing.expectError(comms.WifiError.InvalidPassphrase, comms.Esp32C6.validateCredentials("Net", &long_pw, .wpa3_sae));

    // Open network with non-empty passphrase rejected.
    try testing.expectError(comms.WifiError.InvalidPassphrase, comms.Esp32C6.validateCredentials("Open", "secret123", .open));

    // AT injection attempts (`"`, `\r`, `\n`, `\`) in SSID or passphrase rejected!
    try testing.expectError(comms.WifiError.InvalidSsid, comms.Esp32C6.validateCredentials("Net\"\r\nAT+RST", "12345678", .wpa2_psk));
    try testing.expectError(comms.WifiError.InvalidPassphrase, comms.Esp32C6.validateCredentials("Net", "pass\"word12", .wpa2_psk));
    try testing.expectError(comms.WifiError.InvalidSsid, comms.Esp32C6.validateCredentials("", "12345678", .wpa2_psk));
}

test "Esp32C6 TLS socket FSM and HTTP transport adapter" {
    var link = comms.bus.MockLinkTransport{};
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    var wifi = comms.Esp32C6.init(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
    });
    link.max_read_chunk = 4;
    link.queueRx("OK\r\nOK\r\nOK\r\n");
    try wifi.powerUp();

    link.clearRx();
    link.max_read_chunk = 64;
    link.queueRx("OK\r\n");
    try wifi.connect("BooksAP", "supersecret1", .wpa2_psk);

    // Invalid host with AT quote injection rejected.
    try testing.expectError(comms.WifiError.InvalidHost, wifi.openTlsSocket("bad\"host", 443, true));

    link.clearRx();
    link.max_read_chunk = 4;
    link.queueRx("OK\r\nOK\r\n");
    try wifi.openTlsSocket("opds.example.org", 443, true);
    try testing.expectEqual(comms.SocketState.tls_open, wifi.socket_state);

    // Second open rejected while socket busy.
    try testing.expectError(comms.WifiError.SocketBusy, wifi.openTlsSocket("other.example.org", 443, true));

    // Send & receive through `asHttpTransport()` adapter.
    link.clearRx();
    link.max_read_chunk = 64;
    link.queueRx("SEND OK\r\n");
    const tr = wifi.asHttpTransport();
    try tr.writeAll(tr.ptr, "GET / HTTP/1.1\r\n\r\n");

    link.clearRx();
    link.queueRx("HTTP/1.1 200 OK\r\n");
    var rx: [32]u8 = undefined;
    const n = try tr.readSome(tr.ptr, &rx);
    try testing.expectEqualStrings("HTTP/1.1 200 OK\r\n", rx[0..n]);

    link.clearRx();
    link.queueRx("OK\r\n");
    try wifi.closeTlsSocket();
    try testing.expectEqual(comms.SocketState.closed, wifi.socket_state);
}

test "Esp32C6 timeout detection and hardware-reset recovery" {
    var link = comms.bus.MockLinkTransport{};
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    var wifi = comms.Esp32C6.init(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
        .cmd_timeout_ms = 50,
    });
    link.max_read_chunk = 4;
    link.queueRx("OK\r\nOK\r\nOK\r\n");
    try wifi.powerUp();

    // Empty RX causes command timeout.
    link.clearRx();
    var scan_buf: [4]comms.ScanEntry = undefined;
    try testing.expectError(comms.WifiError.Timeout, wifi.scanNetworks(&scan_buf));
    try testing.expectEqual(@as(u32, 1), wifi.timeout_count);

    // Hardware reset recovery flushes stale RX, pulses reset_n, and restores `.ready`.
    const rst_before = rst.transitions;
    link.clearRx();
    link.queueRx("GARBAGE_STALE_FRAME");
    link.auto_ok_after_flush = true;
    try wifi.recoverFromTimeout();
    try testing.expect(link.flushed);
    try testing.expectEqual(comms.WifiState.ready, wifi.state);
    try testing.expectEqual(@as(u32, 1), wifi.reset_recoveries);
    try testing.expect(rst.transitions >= rst_before + 2);
}
