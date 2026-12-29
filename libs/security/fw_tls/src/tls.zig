//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig TLS 1.3 (RFC 8446), X.509 v3 verifier, session facade, and
//! RSIP/software crypto provider module exported by `fw_tls`.

pub const crypto = @import("internal/core/crypto.zig");
pub const crypto_api = @import("internal/core/crypto_api.zig");
pub const rsip_backend = @import("internal/core/rsip_backend.zig");
pub const asn1 = @import("internal/core/asn1.zig");
pub const x509 = @import("internal/core/x509.zig");
pub const x509_verify = @import("internal/core/x509_verify.zig");
pub const key_schedule = @import("internal/core/key_schedule.zig");
pub const record = @import("internal/core/record.zig");
pub const handshake = @import("internal/core/handshake.zig");
pub const mtls = @import("internal/core/mtls.zig");
pub const resumption = @import("internal/core/resumption.zig");
pub const client = @import("internal/core/client.zig");
pub const server = @import("internal/core/server.zig");
pub const cfg = @import("internal/cfg.zig");
pub const facade = @import("internal/facade.zig");
pub const mss = @import("internal/mss.zig");
pub const vocab = @import("internal/vocab.zig");

/// Direct Zig session API (zero `extern fn` / C-ABI indirection).
pub const abi = @import("tls_api.zig");

test {
    _ = crypto;
    _ = crypto_api;
    _ = rsip_backend;
    _ = asn1;
    _ = x509;
    _ = x509_verify;
    _ = key_schedule;
    _ = record;
    _ = handshake;
    _ = mtls;
    _ = resumption;
    _ = client;
    _ = server;
}

test {
    _ = interop_tests;
}

const interop_tests = struct {
    const builtin = @import("builtin");
    const std = @import("std");
    const tls = @import("tls.zig");
    const cli = tls.client;
    const res = tls.resumption;
    const srv = tls.server;
    const verify = tls.x509_verify;

    const InteropBufCfg: cli.BufferConfig = .{
        .record_buf_size = 16645,
        .hs_buf_size = 8192,
    };

    const TcpTransport = struct {
        stream: std.Io.net.Stream,
        io: std.Io,

        fn asTransport(self: *TcpTransport) cli.Transport {
            return .{ .ctx = self, .read_fn = readFn, .write_fn = writeFn };
        }

        fn readFn(raw: *anyopaque, out: []u8) cli.TransportError!usize {
            const self: *TcpTransport = @ptrCast(@alignCast(raw));
            var vecs = [_][]u8{out};
            const r = self.stream.readWithControl(self.io, &vecs, &.{}) catch return cli.TransportError.IoError;
            return r.data_len;
        }

        fn writeFn(raw: *anyopaque, data: []const u8) cli.TransportError!usize {
            const self: *TcpTransport = @ptrCast(@alignCast(raw));
            var w = self.stream.writer(self.io, &.{});
            w.interface.writeAll(data) catch return cli.TransportError.IoError;
            return data.len;
        }
    };

    fn hasTool(io: std.Io, gpa: std.mem.Allocator, argv: []const []const u8) bool {
        const r = std.process.run(gpa, io, .{ .argv = argv }) catch return false;
        defer gpa.free(r.stdout);
        defer gpa.free(r.stderr);
        return switch (r.term) {
            .exited => |code| code == 0,
            else => false,
        };
    }

    fn runCmdOk(io: std.Io, gpa: std.mem.Allocator, argv: []const []const u8) !void {
        const r = try std.process.run(gpa, io, .{ .argv = argv });
        defer gpa.free(r.stdout);
        defer gpa.free(r.stderr);
        switch (r.term) {
            .exited => |code| if (code != 0) {
                std.debug.print("cmd failed ({d}): {s}\nstderr: {s}\n", .{ code, argv[0], r.stderr });
                return error.ExternalCommandFailed;
            },
            else => return error.ExternalCommandFailed,
        }
    }

    fn pickFreePort(io: std.Io) !u16 {
        const addr = try std.Io.net.IpAddress.parseIp4("127.0.0.1", 0);
        var listener = try addr.listen(io, .{ .reuse_address = true });
        const port = listener.socket.address.getPort();
        listener.deinit(io);
        return port;
    }

    fn connectWithRetry(io: std.Io, port: u16) !std.Io.net.Stream {
        const addr = try std.Io.net.IpAddress.parseIp4("127.0.0.1", port);
        for (0..60) |_| {
            if (addr.connect(io, .{ .mode = .stream })) |stream| {
                return stream;
            } else |_| {
                io.sleep(.fromMilliseconds(50), .awake) catch {};
            }
        }
        return error.ConnectionRefused;
    }

    /// Generates an ephemeral ECDSA P-256 CA + server cert (SAN=DNS:localhost) +
    /// client cert (EKU=clientAuth) in `dir_path` using OpenSSL 3.x.
    fn generateOpensslFixtures(io: std.Io, gpa: std.mem.Allocator, dir_path: []const u8) !void {
        const ca_key = try std.fmt.allocPrint(gpa, "{s}/ca.key", .{dir_path});
        defer gpa.free(ca_key);
        const ca_crt = try std.fmt.allocPrint(gpa, "{s}/ca.crt", .{dir_path});
        defer gpa.free(ca_crt);
        const srv_key = try std.fmt.allocPrint(gpa, "{s}/srv.key", .{dir_path});
        defer gpa.free(srv_key);
        const srv_csr = try std.fmt.allocPrint(gpa, "{s}/srv.csr", .{dir_path});
        defer gpa.free(srv_csr);
        const srv_crt = try std.fmt.allocPrint(gpa, "{s}/srv.crt", .{dir_path});
        defer gpa.free(srv_crt);
        const srv_ext = try std.fmt.allocPrint(gpa, "{s}/srv.ext", .{dir_path});
        defer gpa.free(srv_ext);
        const cli_key = try std.fmt.allocPrint(gpa, "{s}/cli.key", .{dir_path});
        defer gpa.free(cli_key);
        const cli_csr = try std.fmt.allocPrint(gpa, "{s}/cli.csr", .{dir_path});
        defer gpa.free(cli_csr);
        const cli_crt = try std.fmt.allocPrint(gpa, "{s}/cli.crt", .{dir_path});
        defer gpa.free(cli_crt);
        const cli_ext = try std.fmt.allocPrint(gpa, "{s}/cli.ext", .{dir_path});
        defer gpa.free(cli_ext);

        try std.Io.Dir.cwd().writeFile(io, .{
            .sub_path = srv_ext,
            .data = "basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost\n",
        });
        try std.Io.Dir.cwd().writeFile(io, .{
            .sub_path = cli_ext,
            .data = "basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\nsubjectAltName=DNS:ra8-client.local\n",
        });

        // Root CA (ECDSA P-256)
        try runCmdOk(io, gpa, &.{
            "openssl", "req",                     "-x509",   "-newkey",                           "ec",      "-pkeyopt",                      "ec_paramgen_curve:prime256v1",
            "-nodes",  "-keyout",                 ca_key,    "-out",                              ca_crt,    "-days",                         "2",
            "-subj",   "/CN=RA8 Interop Root CA", "-addext", "basicConstraints=critical,CA:TRUE", "-addext", "keyUsage=critical,keyCertSign",
        });

        // Server cert signed by CA
        try runCmdOk(io, gpa, &.{
            "openssl",       "req",     "-newkey", "ec",   "-pkeyopt", "ec_paramgen_curve:prime256v1",
            "-nodes",        "-keyout", srv_key,   "-out", srv_csr,    "-subj",
            "/CN=localhost",
        });
        try runCmdOk(io, gpa, &.{
            "openssl",         "x509", "-req",  "-in",   srv_csr, "-CA",      ca_crt,  "-CAkey", ca_key,
            "-CAcreateserial", "-out", srv_crt, "-days", "2",     "-extfile", srv_ext,
        });

        // Client cert (Ed25519) signed by CA
        try runCmdOk(io, gpa, &.{
            "openssl",              "req",   "-newkey", "ed25519", "-nodes",
            "-keyout",              cli_key, "-out",    cli_csr,   "-subj",
            "/CN=ra8-client.local",
        });
        try runCmdOk(io, gpa, &.{
            "openssl",         "x509", "-req",  "-in",   cli_csr, "-CA",      ca_crt,  "-CAkey", ca_key,
            "-CAcreateserial", "-out", cli_crt, "-days", "2",     "-extfile", cli_ext,
        });
    }

    fn readPemCertToDer(io: std.Io, path: []const u8, out_der: []u8) ![]u8 {
        var pem_buf: [4096]u8 = undefined;
        const pem = try std.Io.Dir.cwd().readFile(io, path, &pem_buf);
        return try x509.decodePemCert(pem, out_der);
    }

    fn readLineFromClient(
        tls_client: anytype,
        tr: cli.Transport,
        out: []u8,
    ) ![]u8 {
        var total: usize = 0;
        while (total < out.len) {
            const n = try tls_client.recv(tr, out[total..]);
            if (n == 0) break;
            total += n;
            if (std.mem.indexOfScalar(u8, out[0..total], '\n') != null) break;
        }
        return out[0..total];
    }

    test "RA8FW-1724: live interop fw_tls.TlsClient <-> OpenSSL 3.x s_server (TLS 1.3 + ALPN + KeyUpdate)" {
        if (builtin.os.tag == .freestanding) return;
        const io = std.testing.io;
        const gpa = std.testing.allocator;
        if (!hasTool(io, gpa, &.{ "openssl", "version" })) return error.SkipZigTest;

        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        const dir_path = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}", .{tmp.sub_path});
        defer gpa.free(dir_path);

        try generateOpensslFixtures(io, gpa, dir_path);
        const ca_crt = try std.fmt.allocPrint(gpa, "{s}/ca.crt", .{dir_path});
        defer gpa.free(ca_crt);
        const srv_crt = try std.fmt.allocPrint(gpa, "{s}/srv.crt", .{dir_path});
        defer gpa.free(srv_crt);
        const srv_key = try std.fmt.allocPrint(gpa, "{s}/srv.key", .{dir_path});
        defer gpa.free(srv_key);

        const port = try pickFreePort(io);
        const accept_arg = try std.fmt.allocPrint(gpa, "127.0.0.1:{d}", .{port});
        defer gpa.free(accept_arg);

        var child = try std.process.spawn(io, .{
            .argv = &.{
                "openssl",  "s_server",    "-tls1_3",
                "-accept",  accept_arg,    "-cert",
                srv_crt,    "-key",        srv_key,
                "-alpn",    "h2,http/1.1", "-rev",
                "-naccept", "1",
            },
            .stdin = .ignore,
            .stdout = .ignore,
            .stderr = .ignore,
        });
        defer {
            child.kill(io);
        }

        const stream = try connectWithRetry(io, port);
        defer stream.close(io);
        var tcp = TcpTransport{ .stream = stream, .io = io };

        var ca_der_buf: [2048]u8 = undefined;
        const ca_der = try readPemCertToDer(io, ca_crt, &ca_der_buf);
        var store: verify.TrustStore = .{};
        try store.addDer(ca_der);

        var rng = crypto.DeterministicRng.init(@splat(0x71));
        var prov = crypto.SoftwareProvider.init(&rng);
        const now_s: i64 = @intCast(std.Io.Clock.real.now(io).toSeconds());

        var tls_client = cli.TlsClient(crypto.SoftwareProvider, InteropBufCfg).init(&prov, .{
            .server_name = "localhost",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now_s,
            .alpn_protocols = &.{ "http/1.1", "h2" },
        });
        defer tls_client.deinit();

        try tls_client.handshake(tcp.asTransport());
        try std.testing.expect(tls_client.isConnected());
        try std.testing.expect(tls_client.cert_verified);
        try std.testing.expectEqualStrings("h2", tls_client.negotiatedAlpn().?);

        // Send line to `openssl s_server -rev` and verify reversed echo.
        _ = try tls_client.send(tcp.asTransport(), "ra8-openssl-interop\n");
        var rx: [128]u8 = undefined;
        const line1 = try readLineFromClient(&tls_client, tcp.asTransport(), &rx);
        try std.testing.expectEqualStrings("poretni-lssnepo-8ar\n", line1);

        // Live TLS 1.3 KeyUpdate against OpenSSL 3.x!
        try tls_client.initiateKeyUpdate(tcp.asTransport(), true);
        _ = try tls_client.send(tcp.asTransport(), "post-keyupdate\n");
        const line2 = try readLineFromClient(&tls_client, tcp.asTransport(), &rx);
        try std.testing.expectEqualStrings("etadpuyek-tsop\n", line2);

        try tls_client.close(tcp.asTransport());
    }

    test "RA8FW-1724: live interop OpenSSL 3.x s_client <-> fw_tls.TlsServer (TLS 1.3 + ALPN + NST)" {
        if (builtin.os.tag == .freestanding) return;
        const io = std.testing.io;
        const gpa = std.testing.allocator;
        if (!hasTool(io, gpa, &.{ "openssl", "version" })) return error.SkipZigTest;

        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        const dir_path = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}", .{tmp.sub_path});
        defer gpa.free(dir_path);

        // Generate Ed25519 CA + server cert via OpenSSL so we can also extract the raw Ed25519 seed cleanly,
        // or build our own DER cert and write PEM CA file for OpenSSL s_client!
        var rng = crypto.DeterministicRng.init(@splat(0x72));
        var prov = crypto.SoftwareProvider.init(&rng);
        var ca_sk: [32]u8 = undefined;
        var ca_pk: [32]u8 = undefined;
        var srv_sk: [32]u8 = undefined;
        var srv_pk: [32]u8 = undefined;
        try prov.ed25519Keypair(&ca_sk, &ca_pk);
        try prov.ed25519Keypair(&srv_sk, &srv_pk);

        var ca_der_b: [1280]u8 = undefined;
        var srv_der_b: [1280]u8 = undefined;
        const ca_der = try buildSelfTestCert(&prov, 1, "RA8 Zig Interop CA", "RA8 Zig Interop CA", true, ca_pk, ca_sk, &ca_der_b);
        const srv_der = try buildSelfTestCert(&prov, 2, "localhost", "RA8 Zig Interop CA", false, srv_pk, ca_sk, &srv_der_b);

        // Encode CA DER as PEM for `openssl s_client -CAfile`.
        var ca_pem_buf: [2048]u8 = undefined;
        const ca_pem = encodePemCert(ca_der, &ca_pem_buf);
        const ca_pem_path = try std.fmt.allocPrint(gpa, "{s}/zig_ca.pem", .{dir_path});
        defer gpa.free(ca_pem_path);
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = ca_pem_path, .data = ca_pem });

        const addr = try std.Io.net.IpAddress.parseIp4("127.0.0.1", 0);
        var listener = try addr.listen(io, .{ .reuse_address = true });
        defer listener.deinit(io);
        const port = listener.socket.address.getPort();
        const connect_arg = try std.fmt.allocPrint(gpa, "127.0.0.1:{d}", .{port});
        defer gpa.free(connect_arg);

        var child = try std.process.spawn(io, .{
            .argv = &.{
                "openssl",     "s_client",             "-tls1_3",
                "-connect",    connect_arg,            "-CAfile",
                ca_pem_path,   "-verify_return_error", "-verify_hostname",
                "localhost",   "-servername",          "localhost",
                "-alpn",       "h2",                   "-quiet",
                "-no_ign_eof",
            },
            .stdin = .pipe,
            .stdout = .pipe,
            .stderr = .ignore,
        });
        defer child.kill(io);

        // Write message to s_client stdin so it sends over TLS once handshake finishes.
        if (child.stdin) |stdin_file| {
            var sw = stdin_file.writer(io, &.{});
            try sw.interface.writeAll("hello-from-openssl-sclient\n");
        }

        const stream = try listener.accept(io);
        defer stream.close(io);
        var tcp = TcpTransport{ .stream = stream, .io = io };

        var cache: res.SessionCache = .{};
        defer cache.zeroizeAll();
        const srv_chain = [_][]const u8{srv_der};
        var tls_server = srv.TlsServer(crypto.SoftwareProvider, InteropBufCfg).init(&prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .alpn_protocols = &.{"h2"},
            .session_cache = &cache,
        });
        defer tls_server.deinit();

        try tls_server.acceptClientHello(tcp.asTransport());
        try tls_server.finishHandshake(tcp.asTransport());
        try std.testing.expectEqualStrings("localhost", tls_server.sni().?);
        try std.testing.expectEqualStrings("h2", tls_server.negotiatedAlpn().?);

        var rx: [128]u8 = undefined;
        const n = try tls_server.recv(tcp.asTransport(), &rx);
        try std.testing.expectEqualStrings("hello-from-openssl-sclient\n", rx[0..n]);

        _ = try tls_server.send(tcp.asTransport(), "ack-from-fw-tls\n");
        try tls_server.close(tcp.asTransport());

        if (child.stdout) |stdout_file| {
            var out_buf: [256]u8 = undefined;
            var sr = stdout_file.reader(io, &.{});
            const got = sr.interface.readSliceShort(&out_buf) catch 0;
            try std.testing.expect(std.mem.indexOf(u8, out_buf[0..got], "ack-from-fw-tls") != null);
        }
    }

    test "RA8FW-1724: live interop fw_tls.TlsClient <-> Go crypto/tls server (TLS 1.3 + ALPN + PSK resumption)" {
        if (builtin.os.tag == .freestanding) return;
        const io = std.testing.io;
        const gpa = std.testing.allocator;
        if (!hasTool(io, gpa, &.{ "openssl", "version" })) return error.SkipZigTest;
        if (!hasTool(io, gpa, &.{ "go", "version" })) return error.SkipZigTest;

        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        const dir_path = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}", .{tmp.sub_path});
        defer gpa.free(dir_path);

        try generateOpensslFixtures(io, gpa, dir_path);
        const ca_crt = try std.fmt.allocPrint(gpa, "{s}/ca.crt", .{dir_path});
        defer gpa.free(ca_crt);
        const srv_crt = try std.fmt.allocPrint(gpa, "{s}/srv.crt", .{dir_path});
        defer gpa.free(srv_crt);
        const srv_key = try std.fmt.allocPrint(gpa, "{s}/srv.key", .{dir_path});
        defer gpa.free(srv_key);

        // Emit ephemeral Go TLS 1.3 server source into temp dir (cleaned up automatically; zero .go files in repo).
        const go_src_path = try std.fmt.allocPrint(gpa, "{s}/tls_interop_srv.go", .{dir_path});
        defer gpa.free(go_src_path);
        const go_src =
            \\package main
            \\import (
            \\  "bufio"
            \\  "crypto/tls"
            \\  "fmt"
            \\  "net"
            \\  "os"
            \\)
            \\func main() {
            \\  cert, err := tls.LoadX509KeyPair(os.Args[1], os.Args[2])
            \\  if err != nil { panic(err) }
            \\  cfg := &tls.Config{
            \\    MinVersion: tls.VersionTLS13,
            \\    MaxVersion: tls.VersionTLS13,
            \\    Certificates: []tls.Certificate{cert},
            \\    NextProtos: []string{"h2", "http/1.1"},
            \\  }
            \\  ln, err := tls.Listen("tcp", "127.0.0.1:0", cfg)
            \\  if err != nil { panic(err) }
            \\  defer ln.Close()
            \\  _, port, _ := net.SplitHostPort(ln.Addr().String())
            \\  fmt.Printf("PORT=%s\n", port)
            \\  for i := 0; i < 2; i++ {
            \\    c, err := ln.Accept()
            \\    if err != nil { panic(err) }
            \\    tc := c.(*tls.Conn)
            \\    if err := tc.Handshake(); err != nil { panic(err) }
            \\    st := tc.ConnectionState()
            \\    r := bufio.NewReader(tc)
            \\    line, _ := r.ReadString('\n')
            \\    fmt.Fprintf(tc, "resumed=%v alpn=%s echo=%s", st.DidResume, st.NegotiatedProtocol, line)
            \\    tc.Close()
            \\  }
            \\}
        ;
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = go_src_path, .data = go_src });

        var child = try std.process.spawn(io, .{
            .argv = &.{ "go", "run", go_src_path, srv_crt, srv_key },
            .stdin = .ignore,
            .stdout = .pipe,
            .stderr = .ignore,
        });
        defer child.kill(io);

        // Read `PORT=<N>\n` from Go server stdout.
        var port_line: [64]u8 = undefined;
        var port_len: usize = 0;
        if (child.stdout) |stdout_file| {
            var sr = stdout_file.reader(io, &.{});
            while (port_len < port_line.len) {
                const got = sr.interface.readSliceShort(port_line[port_len .. port_len + 1]) catch break;
                if (got == 0) break;
                if (port_line[port_len] == '\n') break;
                port_len += 1;
            }
        }
        const line_str = std.mem.trimEnd(u8, port_line[0..port_len], "\r\n");
        if (!std.mem.startsWith(u8, line_str, "PORT=")) return error.GoServerDidNotStart;
        const port = try std.fmt.parseInt(u16, line_str[5..], 10);

        var ca_der_buf: [2048]u8 = undefined;
        const ca_der = try readPemCertToDer(io, ca_crt, &ca_der_buf);
        var store: verify.TrustStore = .{};
        try store.addDer(ca_der);

        var rng = crypto.DeterministicRng.init(@splat(0x73));
        var prov = crypto.SoftwareProvider.init(&rng);
        const now_s: i64 = @intCast(std.Io.Clock.real.now(io).toSeconds());

        // Connection 1: Full TLS 1.3 handshake with Go crypto/tls -> receives Go's NewSessionTicket!
        var ticket: res.SessionTicket = undefined;
        {
            const stream = try connectWithRetry(io, port);
            defer stream.close(io);
            var tcp = TcpTransport{ .stream = stream, .io = io };

            var tls_client = cli.TlsClient(crypto.SoftwareProvider, InteropBufCfg).init(&prov, .{
                .server_name = "localhost",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now_s,
                .alpn_protocols = &.{ "http/1.1", "h2" },
            });
            defer tls_client.deinit();

            try tls_client.handshake(tcp.asTransport());
            try std.testing.expect(!tls_client.isResumed());
            try std.testing.expectEqualStrings("h2", tls_client.negotiatedAlpn().?);

            _ = try tls_client.send(tcp.asTransport(), "conn1\n");
            var rx: [128]u8 = undefined;
            const reply = try readLineFromClient(&tls_client, tcp.asTransport(), &rx);
            try std.testing.expectEqualStrings("resumed=false alpn=h2 echo=conn1\n", reply);

            const tptr = tls_client.lastSessionTicket() orelse return error.MissingGoSessionTicket;
            ticket = tptr.*;
            try tls_client.close(tcp.asTransport());
        }
        defer ticket.zeroize();

        // Connection 2: Live PSK+(EC)DHE session resumption against Go crypto/tls!
        {
            const stream = try connectWithRetry(io, port);
            defer stream.close(io);
            var tcp = TcpTransport{ .stream = stream, .io = io };

            var tls_client = cli.TlsClient(crypto.SoftwareProvider, InteropBufCfg).init(&prov, .{
                .server_name = "localhost",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now_s,
                .alpn_protocols = &.{ "h2", "http/1.1" },
                .resumption_ticket = &ticket,
            });
            defer tls_client.deinit();

            try tls_client.handshake(tcp.asTransport());
            try std.testing.expect(tls_client.isResumed());
            try std.testing.expectEqualStrings("h2", tls_client.negotiatedAlpn().?);

            _ = try tls_client.send(tcp.asTransport(), "conn2\n");
            var rx: [128]u8 = undefined;
            const reply = try readLineFromClient(&tls_client, tcp.asTransport(), &rx);
            try std.testing.expectEqualStrings("resumed=true alpn=h2 echo=conn2\n", reply);
            try tls_client.close(tcp.asTransport());
        }
    }

    fn encodePemCert(der: []const u8, out: []u8) []const u8 {
        const header = "-----BEGIN CERTIFICATE-----\n";
        const footer = "\n-----END CERTIFICATE-----\n";
        @memcpy(out[0..header.len], header);
        const enc = std.base64.standard.Encoder.encode(out[header.len..], der);
        const end = header.len + enc.len;
        @memcpy(out[end .. end + footer.len], footer);
        return out[0 .. end + footer.len];
    }

    fn buildName(buf: []u8, cn: []const u8) ![]const u8 {
        var b1: [96]u8 = undefined;
        var w1 = asn1.DerWriter.init(&b1);
        try w1.writeOid(&asn1.Oid.common_name);
        try w1.writeTlv(asn1.Tag.utf8_string, cn);
        var b2: [128]u8 = undefined;
        var w2 = asn1.DerWriter.init(&b2);
        try w2.writeTlv(asn1.Tag.sequence, w1.written());
        var b3: [160]u8 = undefined;
        var w3 = asn1.DerWriter.init(&b3);
        try w3.writeTlv(asn1.Tag.set, w2.written());
        var w = asn1.DerWriter.init(buf);
        try w.writeTlv(asn1.Tag.sequence, w3.written());
        return w.written();
    }

    fn buildSelfTestCert(
        prov: anytype,
        serial: u32,
        subject_cn: []const u8,
        issuer_cn: []const u8,
        is_ca: bool,
        subj_pk: [32]u8,
        issuer_sk: [32]u8,
        out: []u8,
    ) ![]u8 {
        var alg_in: [16]u8 = undefined;
        var wa = asn1.DerWriter.init(&alg_in);
        try wa.writeOid(&asn1.Oid.ed25519);
        var alg_b: [24]u8 = undefined;
        var waa = asn1.DerWriter.init(&alg_b);
        try waa.writeTlv(asn1.Tag.sequence, wa.written());
        const alg_der = waa.written();

        var tbs_in: [1024]u8 = undefined;
        var wt = asn1.DerWriter.init(&tbs_in);
        var ver_b: [8]u8 = undefined;
        var wv = asn1.DerWriter.init(&ver_b);
        try wv.writeSmallInt(2);
        try wt.writeTlv(asn1.Tag.ctx_constructed_0, wv.written());
        try wt.writeSmallInt(serial);
        try wt.writeRaw(alg_der);

        var iss_b: [192]u8 = undefined;
        try wt.writeRaw(try buildName(&iss_b, issuer_cn));
        var val_in: [48]u8 = undefined;
        var wval = asn1.DerWriter.init(&val_in);
        try wval.writeTlv(asn1.Tag.utc_time, "250101000000Z");
        try wval.writeTlv(asn1.Tag.utc_time, "281231235959Z");
        try wt.writeTlv(asn1.Tag.sequence, wval.written());
        var sub_b: [192]u8 = undefined;
        try wt.writeRaw(try buildName(&sub_b, subject_cn));

        var spki_in: [64]u8 = undefined;
        var ws = asn1.DerWriter.init(&spki_in);
        try ws.writeRaw(alg_der);
        try ws.writeBitString(&subj_pk);
        try wt.writeTlv(asn1.Tag.sequence, ws.written());

        var exts_in: [320]u8 = undefined;
        var we = asn1.DerWriter.init(&exts_in);
        {
            var bc_in: [8]u8 = undefined;
            var wbc = asn1.DerWriter.init(&bc_in);
            if (is_ca) try wbc.writeTlv(asn1.Tag.boolean, &.{0xFF});
            var bc_seq: [16]u8 = undefined;
            var wbcs = asn1.DerWriter.init(&bc_seq);
            try wbcs.writeTlv(asn1.Tag.sequence, wbc.written());
            var ext_b: [40]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_basic_constraints);
            try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
            try wex.writeTlv(asn1.Tag.octet_string, wbcs.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }
        {
            var ku_bs: [8]u8 = undefined;
            var wku = asn1.DerWriter.init(&ku_bs);
            try wku.writeBitString(&.{if (is_ca) @as(u8, 0x04) else @as(u8, 0x80)});
            var ext_b: [32]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_key_usage);
            try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
            try wex.writeTlv(asn1.Tag.octet_string, wku.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }
        if (!is_ca) {
            var eku_in: [24]u8 = undefined;
            var wek = asn1.DerWriter.init(&eku_in);
            try wek.writeOid(&asn1.Oid.eku_server_auth);
            var eku_seq: [32]u8 = undefined;
            var weks = asn1.DerWriter.init(&eku_seq);
            try weks.writeTlv(asn1.Tag.sequence, wek.written());
            var ext_b: [48]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_extended_key_usage);
            try wex.writeTlv(asn1.Tag.octet_string, weks.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());

            var san_in: [96]u8 = undefined;
            var wsan = asn1.DerWriter.init(&san_in);
            try wsan.writeTlv(asn1.Tag.ctx_primitive_2, subject_cn);
            var san_seq: [112]u8 = undefined;
            var wsans = asn1.DerWriter.init(&san_seq);
            try wsans.writeTlv(asn1.Tag.sequence, wsan.written());
            var ext_s: [128]u8 = undefined;
            var wexs = asn1.DerWriter.init(&ext_s);
            try wexs.writeOid(&asn1.Oid.ext_subject_alt_name);
            try wexs.writeTlv(asn1.Tag.octet_string, wsans.written());
            try we.writeTlv(asn1.Tag.sequence, wexs.written());
        }
        var exts_seq: [352]u8 = undefined;
        var wes = asn1.DerWriter.init(&exts_seq);
        try wes.writeTlv(asn1.Tag.sequence, we.written());
        try wt.writeTlv(asn1.Tag.ctx_constructed_3, wes.written());

        var tbs_tlv: [1100]u8 = undefined;
        var wtbs = asn1.DerWriter.init(&tbs_tlv);
        try wtbs.writeTlv(asn1.Tag.sequence, wt.written());
        const tbs_bytes = wtbs.written();

        var sig: [64]u8 = undefined;
        try prov.ed25519Sign(issuer_sk, tbs_bytes, &sig);

        var cert_in: [1300]u8 = undefined;
        var wc = asn1.DerWriter.init(&cert_in);
        try wc.writeRaw(tbs_bytes);
        try wc.writeRaw(alg_der);
        try wc.writeBitString(&sig);

        var wout = asn1.DerWriter.init(out);
        try wout.writeTlv(asn1.Tag.sequence, wc.written());
        return out[0..wout.pos];
    }
};
