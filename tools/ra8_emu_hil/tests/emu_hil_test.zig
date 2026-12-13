//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit and CLI tests for tools/ra8_emu_hil.

const std = @import("std");
const lib = @import("ra8_emu_hil");
const tool_options = @import("tool_options");

const fs_util = lib.fs_util;
const schema = lib.hil_schema;
const sw4 = lib.hil_sw4;
const fixtures = lib.emu_fixtures;
const resolve = lib.emu_resolve;
const probes = lib.hil_probes;

fn runCli(argv: []const []const u8) !std.process.RunResult {
    return std.process.run(std.testing.allocator, std.testing.io, .{ .argv = argv });
}

fn freeRunResult(res: std.process.RunResult) void {
    std.testing.allocator.free(res.stdout);
    std.testing.allocator.free(res.stderr);
}

test "stored zip places mimetype first with 1980-01-01 fixed timestamp" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    const alloc = std.testing.allocator;

    const root_abs = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root_abs);

    try tmp.dir.createDirPath(io, "in/OEBPS");
    try tmp.dir.writeFile(io, .{ .sub_path = "in/OEBPS/b.xhtml", .data = "<html/>" });
    try tmp.dir.writeFile(io, .{ .sub_path = "in/mimetype", .data = "application/epub+zip" });

    const in_dir = try std.fs.path.join(alloc, &.{ root_abs, "in" });
    defer alloc.free(in_dir);
    const out_epub = try std.fs.path.join(alloc, &.{ root_abs, "book.epub" });
    defer alloc.free(out_epub);

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    try fixtures.packEpubDir(arena.allocator(), io, in_dir, out_epub);

    const packed_bytes = try fs_util.readFileAlloc(alloc, io, out_epub);
    defer alloc.free(packed_bytes);
    try std.testing.expect(std.mem.startsWith(u8, packed_bytes, "PK\x03\x04"));
    // Header at offset 10..14 has dos_time=0x0000, dos_date=0x0021 (1980-01-01).
    try std.testing.expectEqualSlices(u8, &.{ 0x00, 0x00, 0x21, 0x00 }, packed_bytes[10..14]);
    // Local file #1 name at offset 30..38 is "mimetype".
    try std.testing.expectEqualStrings("mimetype", packed_bytes[30..38]);
}

test "ppm color counter counts unique 24-bit pixels and handles invalid headers" {
    const alloc = std.testing.allocator;
    const valid = "P6\n# comment\n2 2\n255\n" ++
        "\xff\x00\x00\x00\xff\x00\xff\x00\x00\x00\x00\xff";
    try std.testing.expectEqual(@as(usize, 3), try fixtures.countPpmColors(alloc, valid));
    try std.testing.expectEqual(@as(usize, 0), try fixtures.countPpmColors(alloc, "P3\n1 1\n255\n1 2 3"));
    try std.testing.expectEqual(@as(usize, 0), try fixtures.countPpmColors(alloc, ""));
}

test "emu_extra_args maps sd, touch, and click classes" {
    const alloc = std.testing.allocator;
    const a1 = try fixtures.formatEmuExtraArgs(alloc, "sd_font_render", "/tmp/sd.img", "");
    defer alloc.free(a1);
    try std.testing.expectEqualStrings("--sd /tmp/sd.img ", a1);

    const a2 = try fixtures.formatEmuExtraArgs(alloc, "touch_demo", "", "");
    defer alloc.free(a2);
    try std.testing.expectEqualStrings("--touch 250,250 ", a2);

    const a3 = try fixtures.formatEmuExtraArgs(alloc, "battery_monitor_demo", "", "");
    defer alloc.free(a3);
    try std.testing.expectEqualStrings("--click ", a3);
}

test "uartExpectOverride returns divergent banners" {
    try std.testing.expectEqualStrings("touch: open=OK pts=1 x=250 y=250", fixtures.uartExpectOverride("touch_demo").?);
    try std.testing.expectEqualStrings("lpm_deep: woke", fixtures.uartExpectOverride("lpm_deep_sleep_demo").?);
    try std.testing.expect(fixtures.uartExpectOverride("uart_hello") == null);
}

test "parseHilExpect unquotes HIL_EXPECT assignment" {
    const conf = "HIL_PORT=UART0\nHIL_EXPECT=\"hello, world!\"\nHIL_TIMEOUT=10\n";
    try std.testing.expectEqualStrings("hello, world!", fixtures.parseHilExpect(conf).?);
}

test "isYieldRequested detects Phase, phase, and yield_requested" {
    const alloc = std.testing.allocator;
    try std.testing.expect(resolve.isYieldRequested(alloc, "{\"BoardID\":\"b1\",\"Phase\":\"yield_requested\"}"));
    try std.testing.expect(resolve.isYieldRequested(alloc, "{\"phase\":\"yield_requested\"}"));
    try std.testing.expect(resolve.isYieldRequested(alloc, "{\"yield_requested\":true}"));
    try std.testing.expect(!resolve.isYieldRequested(alloc, "{\"Phase\":\"active\"}"));
    try std.testing.expect(!resolve.isYieldRequested(alloc, "not json"));
}

test "writeOverrideJson and readOverrideField round-trip cleanly" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    const root_abs = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root_abs);
    const ov_path = try std.fs.path.join(alloc, &.{ root_abs, "sub", "override.json" });
    defer alloc.free(ov_path);

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    try resolve.writeOverrideJson(arena.allocator(), io, ov_path, "deadbeef1234", "true");

    const commit = try resolve.readOverrideField(arena.allocator(), io, ov_path, "commit");
    const force = try resolve.readOverrideField(arena.allocator(), io, ov_path, "force_recompile");
    try std.testing.expectEqualStrings("deadbeef1234", commit);
    try std.testing.expectEqualStrings("true", force);

    try resolve.writeOverrideJson(arena.allocator(), io, ov_path, "", "false");
    const empty_commit = try resolve.readOverrideField(arena.allocator(), io, ov_path, "commit");
    const force_false = try resolve.readOverrideField(arena.allocator(), io, ov_path, "force_recompile");
    try std.testing.expectEqualStrings("", empty_commit);
    try std.testing.expectEqualStrings("false", force_false);
}

test "formatJsonField extracts scalar strings and booleans" {
    const alloc = std.testing.allocator;
    const payload = "{\"commit\":\"abc123\",\"custom_commit\":true,\"force_recompile\":false}";
    const c = (try resolve.formatJsonField(alloc, payload, "commit")).?;
    defer alloc.free(c);
    try std.testing.expectEqualStrings("abc123", c);
    const b = (try resolve.formatJsonField(alloc, payload, "custom_commit")).?;
    defer alloc.free(b);
    try std.testing.expectEqualStrings("true", b);
}

test "formatCacheKey appends 12-char flags SHA-256" {
    const alloc = std.testing.allocator;
    const k1 = try resolve.formatCacheKey(alloc, "abc", "x86_64", "0.17.0", "-Doptimize=ReleaseFast");
    defer alloc.free(k1);
    const k2 = try resolve.formatCacheKey(alloc, "abc", "x86_64", "0.17.0", "-Doptimize=Debug");
    defer alloc.free(k2);
    try std.testing.expect(std.mem.startsWith(u8, k1, "abc-x86_64-0.17.0-"));
    try std.testing.expectEqual(@as(usize, "abc-x86_64-0.17.0-".len + 12), k1.len);
    try std.testing.expect(!std.mem.eql(u8, k1, k2));
}

test "printManifestHashes hashes ELF files and skips self_build" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    const root_abs = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root_abs);

    try tmp.dir.writeFile(io, .{ .sub_path = "a.elf", .data = "ELFDATA" });
    const elf_abs = try std.fs.path.join(alloc, &.{ root_abs, "a.elf" });
    defer alloc.free(elf_abs);

    var m_buf: std.ArrayList(u8) = .empty;
    var aw = std.Io.Writer.Allocating.fromArrayList(alloc, &m_buf);
    try aw.writer.writeAll("{\"cases\":[{\"id\":\"case_a\",\"mode\":\"uart\",\"elf\":");
    try fs_util.writeJsonString(&aw.writer, elf_abs);
    try aw.writer.writeAll("},{\"id\":\"case_self\",\"self_build\":true,\"elf\":\"/nope\"}]}");
    var m_owned = aw.toArrayList();
    defer m_owned.deinit(alloc);
    try tmp.dir.writeFile(io, .{ .sub_path = "manifest.json", .data = m_owned.items });

    const m_abs = try std.fs.path.join(alloc, &.{ root_abs, "manifest.json" });
    defer alloc.free(m_abs);

    var out_list: std.ArrayList(u8) = .empty;
    var out_aw = std.Io.Writer.Allocating.fromArrayList(alloc, &out_list);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    try resolve.printManifestHashes(arena.allocator(), io, m_abs, &out_aw.writer);
    var out_owned = out_aw.toArrayList();
    defer out_owned.deinit(alloc);

    const expected_hex = fs_util.sha256Hex("ELFDATA");
    try std.testing.expect(std.mem.indexOf(u8, out_owned.items, &expected_hex) != null);
    try std.testing.expect(std.mem.indexOf(u8, out_owned.items, "case_a") != null);
    try std.testing.expect(std.mem.indexOf(u8, out_owned.items, "case_self") == null);
}

test "classifyC6ProbeLog distinguishes PRESENT, ABSENT (77), and ERROR (1)" {
    try std.testing.expectEqual(@as(u8, 0), probes.classifyC6ProbeLog(0, "c6_probe: PASS", "no esp-hosted frame"));
    try std.testing.expectEqual(@as(u8, 77), probes.classifyC6ProbeLog(1, "c6_probe: FAIL no esp-hosted frame mode=2", "no esp-hosted frame"));
    try std.testing.expectEqual(@as(u8, 1), probes.classifyC6ProbeLog(1, "c6_probe: FAIL no esp-hosted frame\nHardFault", "no esp-hosted frame"));
    try std.testing.expectEqual(@as(u8, 1), probes.classifyC6ProbeLog(1, "J-Link error while flashing", "no esp-hosted frame"));
    try std.testing.expectEqual(@as(u8, 1), probes.classifyC6ProbeLog(1, "timeout without pattern", "no esp-hosted frame"));
}

test "evaluateBannerLog checks positive substring and case-insensitive negatives" {
    try std.testing.expect(probes.evaluateBannerLog("boot\nhello, ra8d2!\n", "hello, ra8d2!", "HardFault|FAIL"));
    try std.testing.expect(!probes.evaluateBannerLog("hello, ra8d2!\nhardfault\n", "hello, ra8d2!", "HardFault|FAIL"));
    try std.testing.expect(!probes.evaluateBannerLog("booting...\n", "hello, ra8d2!", "HardFault|FAIL"));
}

test "extractRttAscii decodes J-Link mem lines and strips NULs" {
    const alloc = std.testing.allocator;
    const dump =
        "2200003C = 72 74 74 5F 6C 6F 67 5F  64 65 6D 6F 3A 20 33 0A  rtt_log_demo: 3\n" ++
        "2200004C = 00 00 00 00 00 00 00 00  00 00 00 00 00 00 00 00  \x00\x00..\n";
    const ascii = try probes.extractRttAscii(alloc, dump);
    defer alloc.free(ascii);
    try std.testing.expectEqualStrings("rtt_log_demo: 3..", ascii);
}

fn writeSyntheticLanesRepo(tmp: *std.testing.TmpDir, io: std.Io) !void {
    try tmp.dir.createDirPath(io, "ci");
    try tmp.dir.createDirPath(io, "coprocessor/esp32c6");
    try tmp.dir.createDirPath(io, "examples/ek_ra8d2/hw_validated/hil/blink");
    try tmp.dir.createDirPath(io, "examples/ek_ra8d2/hw_validated/hil/build/ignored");
    try tmp.dir.createDirPath(io, "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe");

    try tmp.dir.writeFile(io, .{
        .sub_path = "coprocessor/esp32c6/pins.env",
        .data = "RA8_SW4_1=OFF\nRA8_SW4_2=OFF\nRA8_SW4_3=ON\nRA8_SW4_4=OFF\n",
    });
    try tmp.dir.writeFile(io, .{ .sub_path = "examples/ek_ra8d2/hw_validated/hil/blink/hil.conf", .data = "HIL_EXPECT=\"ok\"\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "examples/ek_ra8d2/hw_validated/hil/build/ignored/hil.conf", .data = "HIL_EXPECT=\"no\"\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe/hil.conf", .data = "HIL_EXPECT=\"ok\"\n" });
    try tmp.dir.writeFile(io, .{
        .sub_path = "ci/hil-lanes.json",
        .data =
        \\{
        \\  "schema_version": 1,
        \\  "verdicts": {
        \\    "PASS": {"exit_code": 0},
        \\    "FAIL": {"exit_code": 1},
        \\    "USAGE_ERROR": {"exit_code": 2},
        \\    "SKIP": {"exit_code": 0, "probe_exit_code": 77},
        \\    "CONFIG_ERROR": {"exit_code": 78}
        \\  },
        \\  "boards": {
        \\    "ek-ra8d2": {
        \\      "default_lane": "default",
        \\      "sw4_profiles": {
        \\        "default": {
        \\          "aliases": ["hil"],
        \\          "switches": {"1":"ON","2":"OFF","3":"ON","4":"ON","5":"OFF","6":"OFF","7":"OFF","8":"OFF"},
        \\          "lane_defining_switches": ["1","2","3","4"]
        \\        },
        \\        "c6": {
        \\          "aliases": ["esp32c6"],
        \\          "switches": {"1":"OFF","2":"OFF","3":"ON","4":"OFF","5":"OFF","6":"OFF","7":"OFF","8":"OFF"},
        \\          "lane_defining_switches": ["1","2","3","4"],
        \\          "pins_env_source": "coprocessor/esp32c6/pins.env"
        \\        }
        \\      },
        \\      "lanes": {
        \\        "default": {
        \\          "app_roots": ["examples/ek_ra8d2/hw_validated/hil"],
        \\          "required_sw4_profile": "default",
        \\          "coprocessor_probe": null
        \\        },
        \\        "c6": {
        \\          "aliases": ["esp32c6"],
        \\          "app_roots": ["examples/ek_ra8d2/hw_validated/c6"],
        \\          "required_sw4_profile": "c6",
        \\          "coprocessor_probe": {
        \\            "device": "esp32c6",
        \\            "probe_case_id": "examples/ek_ra8d2/hw_validated/c6/c6_spi_probe",
        \\            "probe_app": "c6_spi_probe",
        \\            "present_banner": "c6_probe: PASS esp-hosted link up",
        \\            "absent_banner_pattern": "c6_probe: FAIL no esp-hosted frame",
        \\            "on_absent": "SKIP"
        \\          }
        \\        }
        \\      }
        \\    }
        \\  }
        \\}
        ,
    });
}

test "hil_schema validates, resolves aliases, and discovers non-build apps" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    try writeSyntheticLanesRepo(&tmp, io);
    const root_abs = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root_abs);
    const cfg_abs = try std.fs.path.join(alloc, &.{ root_abs, "ci", "hil-lanes.json" });
    defer alloc.free(cfg_abs);

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var discard: std.ArrayList(u8) = .empty;
    var daw = std.Io.Writer.Allocating.fromArrayList(alloc, &discard);
    defer discard.deinit(alloc);

    var ctx = (try schema.loadAndValidate(arena.allocator(), io, cfg_abs, root_abs, true, &daw.writer)).?;
    defer ctx.deinit();

    const r = (try schema.resolveLane(arena.allocator(), ctx.root_obj, "ek-ra8d2", "esp32c6", null, &.{}, &daw.writer)).?;
    try std.testing.expectEqualStrings("c6", r.lane);
    try std.testing.expectEqualStrings("c6", r.required_sw4_profile.?);

    const hil_apps = (try schema.discoverLaneApps(arena.allocator(), io, ctx.root_obj, "ek-ra8d2", "default", root_abs, &daw.writer)).?;
    try std.testing.expectEqual(@as(usize, 1), hil_apps.len);
    try std.testing.expectEqualStrings("examples/ek_ra8d2/hw_validated/hil/blink", hil_apps[0]);
}

test "verifySw4 enforces unverified/mismatch CONFIG_ERROR 78 and accepts rig file + operator confirmation" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    try writeSyntheticLanesRepo(&tmp, io);
    try tmp.dir.writeFile(io, .{ .sub_path = "rig.env", .data = "RA8_HIL_SW4_PROFILE=c6\n" });

    const root_abs = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root_abs);
    const cfg_abs = try std.fs.path.join(alloc, &.{ root_abs, "ci", "hil-lanes.json" });
    defer alloc.free(cfg_abs);
    const rig_abs = try std.fs.path.join(alloc, &.{ root_abs, "rig.env" });
    defer alloc.free(rig_abs);

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var discard: std.ArrayList(u8) = .empty;
    var daw = std.Io.Writer.Allocating.fromArrayList(alloc, &discard);
    defer discard.deinit(alloc);

    var ctx = (try schema.loadAndValidate(arena.allocator(), io, cfg_abs, root_abs, true, &daw.writer)).?;
    defer ctx.deinit();

    const r_unverified = (try sw4.verifySw4(arena.allocator(), io, ctx.root_obj, "ek-ra8d2", "c6", .{}, &daw.writer)).?;
    try std.testing.expectEqualStrings("CONFIG_ERROR", r_unverified.verdict);
    try std.testing.expectEqual(@as(u8, 78), r_unverified.exit_code);

    const r_mismatch = (try sw4.verifySw4(arena.allocator(), io, ctx.root_obj, "ek-ra8d2", "c6", .{ .sw4_confirmed = "default" }, &daw.writer)).?;
    try std.testing.expectEqualStrings("CONFIG_ERROR", r_mismatch.verdict);
    try std.testing.expectEqual(@as(u8, 78), r_mismatch.exit_code);

    const r_ok = (try sw4.verifySw4(arena.allocator(), io, ctx.root_obj, "ek-ra8d2", "c6", .{ .rig_sw4_file = rig_abs, .sw4_confirmed = "c6" }, &daw.writer)).?;
    try std.testing.expectEqualStrings("PASS", r_ok.verdict);
    try std.testing.expectEqual(@as(u8, 0), r_ok.exit_code);
    try std.testing.expectEqualStrings("rig_config+operator_confirmed", r_ok.verification_source);
}

test "writeRunSummary produces atomic summary JSON with case counts" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    try tmp.dir.writeFile(io, .{ .sub_path = "cases.tsv", .data = "case1\tPASS\ncase2\tSKIP\tabsent\n" });

    const root_abs = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root_abs);
    const cases_abs = try std.fs.path.join(alloc, &.{ root_abs, "cases.tsv" });
    defer alloc.free(cases_abs);
    const sum_abs = try std.fs.path.join(alloc, &.{ root_abs, "summary.json" });
    defer alloc.free(sum_abs);

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    try sw4.writeRunSummary(arena.allocator(), io, sum_abs, "PASS", 0, "ek-ra8d2", "default", "", "", cases_abs, "");

    const json_bytes = try fs_util.readFileAlloc(alloc, io, sum_abs);
    defer alloc.free(json_bytes);
    const parsed = try std.json.parseFromSlice(std.json.Value, alloc, json_bytes, .{});
    defer parsed.deinit();
    const counts = fs_util.jsonObjMap(parsed.value.object, "counts").?;
    try std.testing.expectEqual(@as(i64, 2), fs_util.jsonObjInt(counts, "total").?);
    try std.testing.expectEqual(@as(i64, 1), fs_util.jsonObjInt(counts, "passed").?);
    try std.testing.expectEqual(@as(i64, 1), fs_util.jsonObjInt(counts, "skipped").?);
}

test "cli --selftest exits 0" {
    const res = try runCli(&.{ tool_options.tool_exe, "--selftest" });
    defer freeRunResult(res);
    try std.testing.expect(res.term == .exited and res.term.exited == 0);
    try std.testing.expect(std.mem.indexOf(u8, res.stdout, "PASS") != null);
}

test "cli hil-lanes validate and discover-apps succeed on real repo" {
    const res = try runCli(&.{ tool_options.tool_exe, "hil-lanes", "validate" });
    defer freeRunResult(res);
    try std.testing.expect(res.term == .exited and res.term.exited == 0);
    try std.testing.expect(std.mem.indexOf(u8, res.stdout, "hil-lanes valid:") != null);

    const disc = try runCli(&.{ tool_options.tool_exe, "hil-lanes", "discover-apps", "--board", "ek-ra8d2", "--lane", "c6" });
    defer freeRunResult(disc);
    try std.testing.expect(disc.term == .exited and disc.term.exited == 0);
    try std.testing.expect(std.mem.indexOf(u8, disc.stdout, "c6_spi_probe") != null);
}
