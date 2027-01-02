//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `tools/ra8_verify` (RFC 0002 Rev 2 §2).

const std = @import("std");
const rv = @import("ra8_verify");

const sample_hil_lanes_json =
    \\{
    \\  "schema_version": 1,
    \\  "boards": {
    \\    "ek-ra8d2": {
    \\      "default_lane": "default",
    \\      "sw4_profiles": {
    \\        "default": {
    \\          "description": "Default EK-RA8D2",
    \\          "switches": {"1":"ON","2":"OFF","3":"ON","4":"ON","5":"OFF","6":"OFF","7":"OFF","8":"OFF"}
    \\        },
    \\        "c6": {
    \\          "description": "C6 lane",
    \\          "switches": {"1":"OFF","2":"OFF","3":"ON","4":"OFF","5":"OFF","6":"OFF","7":"OFF","8":"OFF"}
    \\        }
    \\      },
    \\      "lanes": {
    \\        "default": {
    \\          "description": "Default HIL",
    \\          "app_roots": ["examples/ek_ra8d2/hw_validated/hil"],
    \\          "required_sw4_profile": "default",
    \\          "coprocessor_probe": null
    \\        },
    \\        "c6": {
    \\          "description": "C6 HIL",
    \\          "app_roots": ["examples/ek_ra8d2/hw_validated/c6"],
    \\          "required_sw4_profile": "c6",
    \\          "coprocessor_probe": null
    \\        }
    \\      }
    \\    },
    \\    "fpb-ra8e1": {
    \\      "default_lane": "default",
    \\      "sw4_profiles": {},
    \\      "lanes": {
    \\        "default": {
    \\          "description": "FPB-RA8E1",
    \\          "app_roots": ["examples/fpb_ra8e1"],
    \\          "required_sw4_profile": null,
    \\          "coprocessor_probe": null
    \\        }
    \\      }
    \\    }
    \\  }
    \\}
;

test "schema round-trip parse and serialize with fixtures and fault scenarios" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const src: [:0]const u8 =
        \\.{
        \\    .schema_version = 1,
        \\    .shared = .{
        \\        .lanes = .{ "ek-ra8d2" },
        \\        .mode = .uart_scrape,
        \\        .expect = "import_reader: PASS",
        \\        .expect_negative = .{ "FAIL", "HardFault", "TIMEOUT" },
        \\        .hil_timeout_s = 60,
        \\        .fixtures = .{
        \\            .sd_card = .{ .prepopulated = .{ .recipe = .import_reader_epub } },
        \\            .click_board = false,
        \\            .usb_loop = false,
        \\            .ethernet = false,
        \\            .touch_script = .{ .sequence = .{ .{ .x = 420, .y = 520 }, .{ .x = 2148, .y = 2248 } } },
        \\            .sw4_profile = "default",
        \\        },
        \\    },
        \\    .eil = .{
        \\        .budgets = .{
        \\            .max_virtual_ms = 8000,
        \\            .max_instructions = 100_000_000,
        \\        },
        \\        .hardware_truth = .{
        \\            .mpu_violations = .{ .exact = 0 },
        \\            .wdt_underflows = .{ .max = 1 },
        \\        },
        \\        .coverage = .{
        \\            .min_edges = 128,
        \\            .required_symbols = .{ "main", "epub_open" },
        \\        },
        \\        .fault_scenarios = .{
        \\            .{
        \\                .name = "sd_unplug_mid_compile",
        \\                .checkpoint = .{ .uart_contains = "import_reader: mount OK" },
        \\                .actions = .{
        \\                    .{ .at_offset_ms = 10, .kind = .{ .unplug = "sd@spi:0" } },
        \\                },
        \\                .expect = .{ .uart_contains = "import_reader: FAIL", .no_crash = true, .max_virtual_ms = 3000 },
        \\            },
        \\        },
        \\    },
        \\}
    ;

    var diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
    const parsed = try rv.schema.parseVerifyZon(gpa, arena, src, &diag);
    try std.testing.expectEqual(@as(u32, 1), parsed.schema_version);
    try std.testing.expectEqual(rv.schema.VerifyMode.uart_scrape, parsed.shared.mode);
    try std.testing.expectEqualStrings("import_reader: PASS", parsed.shared.expect.?);
    try std.testing.expectEqual(@as(usize, 3), parsed.shared.expect_negative.len);
    try std.testing.expectEqual(rv.schema.SdRecipe.import_reader_epub, parsed.shared.fixtures.sd_card.prepopulated.recipe);
    try std.testing.expectEqual(@as(usize, 2), parsed.shared.fixtures.touch_script.sequence.len);
    try std.testing.expectEqual(@as(usize, 1), parsed.eil.fault_scenarios.len);

    const emitted = try rv.schema.serializeVerifyZon(arena, parsed);
    const emitted_z = try arena.allocSentinel(u8, emitted.len, 0);
    @memcpy(emitted_z[0..emitted.len], emitted);

    var diag2: std.zon.parse.Diagnostics = .{ .errors = &.{} };
    const reparsed = try rv.schema.parseVerifyZon(gpa, arena, emitted_z, &diag2);
    try std.testing.expectEqualStrings(parsed.shared.expect.?, reparsed.shared.expect.?);
    try std.testing.expectEqual(parsed.eil.budgets.max_virtual_ms, reparsed.eil.budgets.max_virtual_ms);
    try std.testing.expectEqualStrings("sd_unplug_mid_compile", reparsed.eil.fault_scenarios[0].name);
}

test "schema monotonicity rejects shared overrides placed inside .eil" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const illegal: [:0]const u8 =
        \\.{
        \\    .schema_version = 1,
        \\    .shared = .{
        \\        .lanes = .{ "ek-ra8d2" },
        \\        .mode = .uart_scrape,
        \\        .expect = "demo: PASS",
        \\    },
        \\    .eil = .{
        \\        .expect = "weakened",
        \\    },
        \\}
    ;

    var diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
    try std.testing.expectError(error.ParseZon, rv.schema.parseVerifyZon(gpa, arena, illegal, &diag));
}

test "schema ticket ID validation enforces YouTrack format" {
    try std.testing.expect(rv.schema.isValidTicketId("RA8FW-1935"));
    try std.testing.expect(rv.schema.isValidTicketId("RA8EMU-1502"));
    try std.testing.expect(rv.schema.isValidTicketId("RA8CI-376"));
    try std.testing.expect(rv.schema.isValidTicketId("RA8HW-42"));
    try std.testing.expect(!rv.schema.isValidTicketId("RA8FW-"));
    try std.testing.expect(!rv.schema.isValidTicketId("TODO-123"));
    try std.testing.expect(!rv.schema.isValidTicketId("RA8FW-12a"));
}

test "app_zon native std.zon parser extracts verification metadata and ignores unknown blocks" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const app_src: [:0]const u8 =
        \\.{
        \\    .name = "tz_dualcore_demo",
        \\    .description = "TrustZone + CPU1 demo",
        \\    .board = "ek_ra8d2",
        \\    .stack_bytes = 4096,
        \\    .trust_zone = true,
        \\    .ns = .{
        \\        .entry_source = "src/ns_main.zig",
        \\        .extra_defines = .{ "NS_BUILD=1" },
        \\    },
        \\    .cpu1_image = true,
        \\    .cpu1 = .{
        \\        .entry_source = "src/cpu1_main.zig",
        \\        .entry_language = .zig,
        \\    },
        \\    .libs = .{ "ra8_hal", "fw_rot" },
        \\    .uses = .{ "fw_app" },
        \\    .unknown_nested = .{ .foo = 1, .bar = .{ "x", "y" } },
        \\}
    ;

    var diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
    const meta = try rv.app_zon.parseAppZonSource(gpa, arena, app_src, "fallback", &diag);
    try std.testing.expect(meta.has_app_zon);
    try std.testing.expectEqualStrings("tz_dualcore_demo", meta.name);
    try std.testing.expectEqual(@as(?u64, 4096), meta.stack_bytes);
    try std.testing.expect(meta.trust_zone);
    try std.testing.expect(meta.has_ns);
    try std.testing.expect(meta.has_cpu1);
    try std.testing.expect(meta.rtos_mod_manager);
    try std.testing.expectEqual(@as(usize, 3), meta.libs.len);
}

test "hil_lanes parser loads boards, lanes, sw4_profiles, and resolves rel_dir" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const cfg = try rv.hil_lanes.parseHilLanesJson(arena, sample_hil_lanes_json);
    try std.testing.expectEqual(@as(i64, 1), cfg.schema_version);
    try std.testing.expectEqual(@as(usize, 2), cfg.boards.len);
    try std.testing.expect(cfg.hasSw4Profile("ek-ra8d2", "default"));
    try std.testing.expect(cfg.hasSw4Profile("ek-ra8d2", "c6"));
    try std.testing.expect(!cfg.hasSw4Profile("ek-ra8d2", "bogus"));
    try std.testing.expect(cfg.isKnownLaneId("ek-ra8d2"));
    try std.testing.expect(cfg.isKnownLaneId("ek-ra8d2:c6"));
    try std.testing.expect(cfg.isKnownLaneId("ra8p1"));

    const lane = cfg.findLaneForRelDir("examples/ek_ra8d2/hw_validated/c6/c6_wifi_join").?;
    try std.testing.expectEqualStrings("ek-ra8d2:c6", lane.canonical_id);
    try std.testing.expectEqualStrings("c6", lane.required_sw4_profile.?);
}

test "hil_conf converter migrates HIL_EMU_ARGS, emu_fixtures, and all modes cleanly" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const lanes_cfg = try rv.hil_lanes.parseHilLanesJson(arena, sample_hil_lanes_json);

    // 1. touch_cal with --touch-seq
    const touch_conf =
        \\HIL_MODE=uart_scrape
        \\HIL_EXPECT="touchcal: ready dim=512x512"
        \\HIL_EXPECT_NEGATIVE="FAIL|HardFault|TIMEOUT"
        \\HIL_EMU_ARGS="--touch-seq 420:520,3868:520,2148:2248"
        \\HIL_TIMEOUT_S=30
    ;
    const legacy_touch = try rv.hil_conf.parseLegacyHilConf(arena, touch_conf);
    const m_touch = try rv.hil_conf.convertLegacyToManifest(
        arena,
        "examples/ek_ra8d2/hw_validated/hil/touch_cal",
        "touch_cal",
        legacy_touch,
        .{ .name = "touch_cal" },
        &lanes_cfg,
    );
    try std.testing.expectEqual(@as(usize, 3), m_touch.shared.fixtures.touch_script.sequence.len);
    try std.testing.expectEqual(@as(u16, 420), m_touch.shared.fixtures.touch_script.sequence[0].x);
    try std.testing.expectEqual(@as(u16, 2248), m_touch.shared.fixtures.touch_script.sequence[2].y);

    // 2. usb_selftest_microsd with --usbhs-loop + blank fat32 SD fixture
    const usb_conf =
        \\HIL_MODE=uart_scrape
        \\HIL_EXPECT="USB SELFTEST MICROSD PASS"
        \\HIL_EXPECT_NEGATIVE="HardFault|FAILED"
        \\HIL_TIMEOUT_S=90
        \\HIL_EMU_ARGS="--usbhs-loop"
    ;
    const m_usb = try rv.hil_conf.convertLegacyToManifest(
        arena,
        "examples/ek_ra8d2/usb_selftest_microsd",
        "usb_selftest_microsd",
        try rv.hil_conf.parseLegacyHilConf(arena, usb_conf),
        .{ .name = "usb_selftest_microsd" },
        &lanes_cfg,
    );
    try std.testing.expect(m_usb.shared.fixtures.usb_loop);
    try std.testing.expectEqual(rv.schema.SdFsType.fat32, m_usb.shared.fixtures.sd_card.blank.fs);

    // 3. eth_tcp mode with RFC 5737 test IP
    const eth_conf =
        \\HIL_MODE=hil_eth_tcp
        \\HIL_BOARD_IP="198.51.100.42"
        \\HIL_PORT=7
        \\HIL_PROTO=tcp
        \\HIL_PAYLOAD_BYTES=256
        \\HIL_BOOT_TIMEOUT_S=25
        \\HIL_PROBE_TIMEOUT_S=15
        \\HIL_EXPECT="[tcpip] echoed 23 bytes"
    ;
    const m_eth = try rv.hil_conf.convertLegacyToManifest(
        arena,
        "examples/ek_ra8d2/rtos_tcpip_tcp_echo",
        "rtos_tcpip_tcp_echo",
        try rv.hil_conf.parseLegacyHilConf(arena, eth_conf),
        .{ .name = "rtos_tcpip_tcp_echo" },
        &lanes_cfg,
    );
    try std.testing.expectEqual(rv.schema.VerifyMode.eth_tcp, m_eth.shared.mode);
    try std.testing.expect(m_eth.shared.fixtures.ethernet);
    try std.testing.expectEqualStrings("198.51.100.42", m_eth.shared.eth_tcp.?.board_ip);
    try std.testing.expectEqual(@as(u16, 7), m_eth.shared.eth_tcp.?.port);

    // 4. RA8P1 app with --part ra8p1
    const npu_conf =
        \\HIL_MODE=uart_scrape
        \\HIL_EXPECT="verdict=PASS"
        \\HIL_EXPECT_NEGATIVE="verdict=FAIL|HardFault"
        \\HIL_TIMEOUT_S=20
        \\HIL_EMU_ARGS="--part ra8p1"
    ;
    const m_npu = try rv.hil_conf.convertLegacyToManifest(
        arena,
        "examples/ra8p1_foundation/npu_smoke",
        "npu_smoke",
        try rv.hil_conf.parseLegacyHilConf(arena, npu_conf),
        .{ .name = "npu_smoke", .board = "ra8p1" },
        &lanes_cfg,
    );
    try std.testing.expectEqual(rv.schema.DeviceOverride.ra8p1, m_npu.eil.device_override.?);
    try std.testing.expectEqualStrings("ra8p1", m_npu.shared.lanes[0]);
}

test "end-to-end convert, check-parity, diff-legacy, manifest export-json, and affected on synthetic repo" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    // Libraries: lib_a <- lib_b <- import_reader
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "libs/lib_a/build.zig.zon"), ".{ .name = .lib_a, .version = \"0.1.0\", .dependencies = .{} }\n");
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "libs/lib_b/build.zig.zon"),
        ".{ .name = .lib_b, .version = \"0.1.0\", .dependencies = .{ .lib_a = .{ .path = \"../lib_a\" } } }\n",
    );

    // App 1: import_reader under ek-ra8d2 default lane
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/import_reader/app.zon"),
        ".{ .name = \"import_reader\", .stack_bytes = 4000, .libs = .{ \"lib_b\" } }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/import_reader/hil.conf"),
        "HIL_MODE=uart_scrape\nHIL_EXPECT=\"import_reader: PASS\"\nHIL_EXPECT_NEGATIVE=\"FAIL|HardFault\"\nHIL_TIMEOUT_S=60\n",
    );

    // App 2: fpb-ra8e1 blink
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/fpb_ra8e1/blink_fpb_ra8e1/app.zon"),
        ".{ .name = \"blink_fpb_ra8e1\", .board = \"fpb_ra8e1\", .stack_bytes = 2000 }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/fpb_ra8e1/blink_fpb_ra8e1/hil.conf"),
        "HIL_MODE=jlink_memprobe\nHIL_PROBE_SYMBOL=\"g_blink_tick\"\nHIL_PROBE_FAILURE_SYMBOL=\"g_blink_err\"\nHIL_PROBE_MIN_ADVANCE=5\nHIL_PROBE_SECONDS=3\nHIL_EMU_ARGS=\"--part fpb-ra8e1\"\n",
    );

    // Convert into an isolated overlay directory (zero mutation to repo)
    const overlay = try rv.fs_util.joinRel(arena, root, "staged_overlay");
    const conv = try rv.hil_conf.runConvertAll(gpa, arena, io, root, false, overlay);
    try std.testing.expectEqual(@as(usize, 2), conv.discovered);
    try std.testing.expectEqual(@as(usize, 2), conv.converted);
    try std.testing.expectEqual(@as(usize, 2), conv.written);
    try std.testing.expectEqual(@as(usize, 0), conv.failed);

    // check-parity against overlay passes with 0 findings
    const parity_rep = try rv.parity.checkParity(gpa, arena, io, root, overlay);
    try std.testing.expect(parity_rep.ok());
    try std.testing.expectEqual(@as(usize, 2), parity_rep.checked_apps);
    try std.testing.expectEqual(@as(usize, 2), parity_rep.lane_root_apps);

    // diff-legacy against overlay matches 2/2 1:1
    const diff_rep = try rv.diff_legacy.runDiffLegacy(gpa, arena, io, root, overlay);
    try std.testing.expect(diff_rep.ok());
    try std.testing.expectEqual(@as(usize, 2), diff_rep.matched);
    try std.testing.expectEqual(@as(usize, 1), diff_rep.ek_ra8d2);
    try std.testing.expectEqual(@as(usize, 1), diff_rep.fpb_ra8e1);

    // manifest export-json emits valid JSON with 90% stack_bytes default & prepopulated SD fixture
    var aw: std.Io.Writer.Allocating = .init(arena);
    const exported_count = try rv.manifest.exportManifestJson(gpa, arena, io, root, .{ .verify_overlay = overlay }, &aw.writer);
    try std.testing.expectEqual(@as(usize, 2), exported_count);
    const json_bytes = try aw.toOwnedSlice();
    const parsed_json = try std.json.parseFromSlice(std.json.Value, arena, json_bytes, .{});
    const cases_arr = parsed_json.value.object.get("cases").?.array.items;
    try std.testing.expectEqual(@as(usize, 2), cases_arr.len);
    const ir_case = cases_arr[0].object;
    try std.testing.expectEqualStrings("import_reader", ir_case.get("app").?.string);
    const msp = ir_case.get("eil").?.object.get("budgets").?.object.get("max_msp_used_bytes").?.integer;
    try std.testing.expectEqual(@as(i64, 3600), msp); // 90% of 4000

    // affected: verify.zon edit -> scoped, arm_build_dirty == false!
    const aff_vzon = try rv.affected.computeAffected(gpa, arena, io, root, overlay, &.{"examples/ek_ra8d2/hw_validated/hil/import_reader/verify.zon"});
    try std.testing.expectEqualStrings("scoped", aff_vzon.mode);
    try std.testing.expect(!aff_vzon.arm_build_dirty);
    try std.testing.expect(aff_vzon.ek_ra8d2.run);
    try std.testing.expectEqual(@as(usize, 1), aff_vzon.ek_ra8d2.apps.len);
    try std.testing.expectEqualStrings("import_reader", aff_vzon.ek_ra8d2.apps[0]);
    try std.testing.expect(!aff_vzon.fpb_ra8e1.run);

    // affected: transitive lib_a -> lib_b -> import_reader!
    const aff_lib = try rv.affected.computeAffected(gpa, arena, io, root, overlay, &.{"libs/lib_a/src/core.zig"});
    try std.testing.expectEqualStrings("scoped", aff_lib.mode);
    try std.testing.expect(aff_lib.arm_build_dirty);
    try std.testing.expectEqual(@as(usize, 2), aff_lib.affected_modules.len);
    try std.testing.expect(aff_lib.ek_ra8d2.run);
    try std.testing.expectEqualStrings("import_reader", aff_lib.ek_ra8d2.apps[0]);
    try std.testing.expect(!aff_lib.fpb_ra8e1.run);

    // affected: tools/eil_harness edit -> arm_build_dirty == false, eil_harness_dirty == true, all 4 boards full + all Tier-2
    const aff_harness = try rv.affected.computeAffected(gpa, arena, io, root, overlay, &.{"tools/eil_harness/src/main.zig"});
    try std.testing.expectEqualStrings("scoped", aff_harness.mode);
    try std.testing.expect(aff_harness.eil_harness_dirty);
    try std.testing.expect(!aff_harness.arm_build_dirty);
    try std.testing.expect(aff_harness.ek_ra8d2.run and std.mem.eql(u8, aff_harness.ek_ra8d2.mode, "full"));
    try std.testing.expect(aff_harness.fpb_ra8e1.run and std.mem.eql(u8, aff_harness.fpb_ra8e1.mode, "full"));
    try std.testing.expect(aff_harness.fpb_ra4t1.run and std.mem.eql(u8, aff_harness.fpb_ra4t1.mode, "full"));
    try std.testing.expect(aff_harness.ra8p1.run and std.mem.eql(u8, aff_harness.ra8p1.mode, "full"));
    try std.testing.expectEqual(@as(usize, 4), aff_harness.tier2_suites.len);

    // affected: docs-only -> skip
    const aff_docs = try rv.affected.computeAffected(gpa, arena, io, root, overlay, &.{"docs/README.md"});
    try std.testing.expectEqualStrings("skip", aff_docs.mode);
}

test "check-parity detects missing verify.zon, bad exclude ticket, msp overflow, and sw4 mismatch" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    // App missing verify.zon
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/missing_app/app.zon"),
        ".{ .name = \"missing_app\" }\n",
    );

    // App with bad exclude ticket
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/bad_exclude/app.zon"),
        ".{ .name = \"bad_exclude\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/bad_exclude/verify.zon"),
        ".{ .schema_version = 1, .exclude = .{ .reason = \"broken\", .ticket = \"NOT_A_TICKET\" }, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .alive } }\n",
    );

    // App with msp budget > stack_bytes + wrong sw4 profile + short expect without flag
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/bad_cfg/app.zon"),
        ".{ .name = \"bad_cfg\", .stack_bytes = 1024 }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/bad_cfg/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .uart_scrape, .expect = \"ok\", .fixtures = .{ .sw4_profile = \"c6\" } }, .eil = .{ .budgets = .{ .max_msp_used_bytes = 2048 } } }\n",
    );

    const rep = try rv.parity.checkParity(gpa, arena, io, root, null);
    try std.testing.expect(!rep.ok());

    var saw_missing = false;
    var saw_ticket = false;
    var saw_msp = false;
    var saw_sw4 = false;
    var saw_short = false;
    for (rep.findings) |f| {
        if (std.mem.eql(u8, f.code, "missing_verify_zon")) saw_missing = true;
        if (std.mem.eql(u8, f.code, "exclude_ticket")) saw_ticket = true;
        if (std.mem.eql(u8, f.code, "msp_budget_exceeds_stack")) saw_msp = true;
        if (std.mem.eql(u8, f.code, "sw4_profile_mismatch")) saw_sw4 = true;
        if (std.mem.eql(u8, f.code, "short_expect")) saw_short = true;
    }
    try std.testing.expect(saw_missing);
    try std.testing.expect(saw_ticket);
    try std.testing.expect(saw_msp);
    try std.testing.expect(saw_sw4);
    try std.testing.expect(saw_short);
}

test "parity detects missing golden_file, duplicate fault_scenarios, eth_tcp without ethernet, and board mismatch" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/eth_bad/app.zon"),
        ".{ .name = \"eth_bad\", .board = \"fpb_ra8e1\" }\n",
    );
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/eth_bad/verify.zon"),
        \\.{
        \\    .schema_version = 1,
        \\    .shared = .{
        \\        .lanes = .{ "ek-ra8d2" },
        \\        .mode = .eth_tcp,
        \\        .eth_tcp = .{ .board_ip = "198.51.100.10", .port = 7 },
        \\        .fixtures = .{ .ethernet = false, .touch_script = .{ .sequence = .{} }, .sw4_profile = "default" },
        \\    },
        \\    .eil = .{
        \\        .display = .{ .golden_file = "tests/golden/does_not_exist" },
        \\        .fault_scenarios = .{
        \\            .{ .name = "dup", .checkpoint = .{ .at_virtual_ms = 100 }, .actions = .{ .{ .kind = .{ .uart_stuck = 0 } } } },
        \\            .{ .name = "dup", .checkpoint = .{ .at_virtual_ms = 200 }, .actions = .{ .{ .kind = .{ .uart_stuck = 0 } } } },
        \\        },
        \\    },
        \\}
    );

    const rep = try rv.parity.checkParity(gpa, arena, io, root, null);
    try std.testing.expect(!rep.ok());

    var saw_eth = false;
    var saw_touch = false;
    var saw_board = false;
    var saw_golden = false;
    var saw_dup = false;
    for (rep.findings) |f| {
        if (std.mem.eql(u8, f.code, "missing_ethernet_fixture")) saw_eth = true;
        if (std.mem.eql(u8, f.code, "empty_touch_seq")) saw_touch = true;
        if (std.mem.eql(u8, f.code, "board_mismatch")) saw_board = true;
        if (std.mem.eql(u8, f.code, "missing_golden_file")) saw_golden = true;
        if (std.mem.eql(u8, f.code, "duplicate_fault_name")) saw_dup = true;
    }
    try std.testing.expect(saw_eth);
    try std.testing.expect(saw_touch);
    try std.testing.expect(saw_board);
    try std.testing.expect(saw_golden);
    try std.testing.expect(saw_dup);
}

test "manifest export-json filters by board/lane and emits ns_elf_rel and cpu1_elf_rel" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/tz_dual/app.zon"),
        ".{ .name = \"tz_dual\", .trust_zone = true, .ns = .{}, .cpu1_image = true, .stack_bytes = 2000 }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/tz_dual/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .uart_scrape, .expect = \"tz_dual: PASS\", .expect_negative = .{ \"FAIL\", \"HardFault\" }, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/c6/c6_probe/app.zon"),
        ".{ .name = \"c6_probe\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/c6/c6_probe/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2:c6\" }, .mode = .uart_scrape, .expect = \"c6_probe: PASS\", .fixtures = .{ .sw4_profile = \"c6\" } } }\n",
    );

    var aw: std.Io.Writer.Allocating = .init(arena);
    const n_c6 = try rv.manifest.exportManifestJson(gpa, arena, io, root, .{ .lane_filter = "ek-ra8d2:c6" }, &aw.writer);
    try std.testing.expectEqual(@as(usize, 1), n_c6);

    var aw2: std.Io.Writer.Allocating = .init(arena);
    const n_def = try rv.manifest.exportManifestJson(gpa, arena, io, root, .{ .lane_filter = "ek-ra8d2" }, &aw2.writer);
    try std.testing.expectEqual(@as(usize, 1), n_def);
    const parsed = try std.json.parseFromSlice(std.json.Value, arena, try aw2.toOwnedSlice(), .{});
    const obj = parsed.value.object.get("cases").?.array.items[0].object;
    try std.testing.expectEqualStrings("zig-out/arm/tz_dual.elf", obj.get("elf_rel").?.string);
    try std.testing.expectEqualStrings("zig-out/arm/tz_dual_ns.elf", obj.get("ns_elf_rel").?.string);
    try std.testing.expectEqualStrings("zig-out/arm/tz_dual_cpu1.elf", obj.get("cpu1_elf_rel").?.string);
    try std.testing.expectEqualStrings("FAIL|HardFault", obj.get("shared").?.object.get("expect_negative_regex").?.string);
}

test "diff-legacy catches deliberate drift in verify.zon" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/drift_app/hil.conf"),
        "HIL_MODE=uart_scrape\nHIL_EXPECT=\"drift_app: PASS\"\nHIL_TIMEOUT_S=45\nHIL_EMU_ARGS=\"--usbhs-loop\"\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/drift_app/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .uart_scrape, .expect = \"drift_app: PASS\", .hil_timeout_s = 10, .fixtures = .{ .usb_loop = false, .sw4_profile = \"default\" } } }\n",
    );

    const diff = try rv.diff_legacy.runDiffLegacy(gpa, arena, io, root, null);
    try std.testing.expect(!diff.ok());
    try std.testing.expectEqual(@as(usize, 1), diff.total_legacy);
    try std.testing.expectEqual(@as(usize, 0), diff.matched);
    try std.testing.expect(diff.diffs.len >= 2);
}

test "affected maps build.zig to full, golden file to scoped no-arm-dirty, and security/rtos/faults to tier2" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "tests/golden/ui_ref/frame.ppm"), "P6\n1 1\n255\n\x00\x00\x00");
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/sec_ui/app.zon"),
        ".{ .name = \"sec_ui\", .trust_zone = true, .cpu1_image = true }\n",
    );
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/sec_ui/verify.zon"),
        \\.{
        \\    .schema_version = 1,
        \\    .shared = .{ .lanes = .{ "ek-ra8d2" }, .mode = .uart_scrape, .expect = "sec_ui: PASS", .fixtures = .{ .sw4_profile = "default" } },
        \\    .eil = .{
        \\        .display = .{ .golden_file = "tests/golden/ui_ref" },
        \\        .fault_scenarios = .{ .{ .name = "bus_cut", .checkpoint = .{ .at_virtual_ms = 50 }, .actions = .{ .{ .kind = .{ .power_cut_sd = 0 } } } } },
        \\    },
        \\}
    );

    const aff_full = try rv.affected.computeAffected(gpa, arena, io, root, null, &.{"build.zig"});
    try std.testing.expectEqualStrings("full", aff_full.mode);
    try std.testing.expect(aff_full.arm_build_dirty);
    try std.testing.expect(aff_full.eil_harness_dirty);
    try std.testing.expectEqual(@as(usize, 4), aff_full.tier2_suites.len);

    const aff_gold = try rv.affected.computeAffected(gpa, arena, io, root, null, &.{"tests/golden/ui_ref/frame.ppm"});
    try std.testing.expectEqualStrings("scoped", aff_gold.mode);
    try std.testing.expect(!aff_gold.arm_build_dirty);
    try std.testing.expect(aff_gold.ek_ra8d2.run);
    try std.testing.expectEqualStrings("sec_ui", aff_gold.ek_ra8d2.apps[0]);
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff_gold.tier2_suites, "test-eil-rtos"));
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff_gold.tier2_suites, "test-eil-security"));
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff_gold.tier2_suites, "test-eil-faults"));
}

test "affected JSON serializer produces parseable JSON" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const rep: rv.affected.AffectedReport = .{
        .mode = "scoped",
        .arm_build_dirty = false,
        .eil_harness_dirty = true,
        .ra8_verify_dirty = false,
        .affected_modules = &.{"libs/core/fw_fs"},
        .ek_ra8d2 = .{ .run = true, .mode = "scoped", .apps = &.{"import_reader"} },
        .fpb_ra8e1 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .fpb_ra4t1 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .ra8p1 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .tier2_suites = &.{"test-eil-faults"},
    };
    var aw: std.Io.Writer.Allocating = .init(arena);
    try rv.affected.writeAffectedJson(&aw.writer, rep);
    const parsed = try std.json.parseFromSlice(std.json.Value, arena, try aw.toOwnedSlice(), .{});
    try std.testing.expectEqualStrings("scoped", parsed.value.object.get("mode").?.string);
    try std.testing.expect(parsed.value.object.get("eil_harness_dirty").?.bool);
}

test "star-hil JSON contract includes all required modes and runner fields" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/rtt_app/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .rtt_scrape, .expect = \"rtt_app: OK\", .rtt = .{ .buf_symbol = \"s_rtt_up_buf\", .buf_bytes = 256 }, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/c6/cam_app/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2:c6\" }, .mode = .c6_camera_livestream, .self_build = true, .camera_livestream = .{ .frame_width = 640, .frame_height = 480 }, .fixtures = .{ .sw4_profile = \"c6\" } } }\n",
    );

    var aw: std.Io.Writer.Allocating = .init(arena);
    const n = try rv.manifest.exportManifestJson(gpa, arena, io, root, .{}, &aw.writer);
    try std.testing.expectEqual(@as(usize, 2), n);
    const parsed = try std.json.parseFromSlice(std.json.Value, arena, try aw.toOwnedSlice(), .{});
    const cases = parsed.value.object.get("cases").?.array.items;

    const cam_shared = cases[0].object.get("shared").?.object;
    try std.testing.expectEqualStrings("c6_camera_livestream", cam_shared.get("mode").?.string);
    try std.testing.expect(cam_shared.get("self_build").?.bool);
    try std.testing.expectEqual(@as(i64, 640), cam_shared.get("camera_livestream").?.object.get("frame_width").?.integer);

    const rtt_shared = cases[1].object.get("shared").?.object;
    try std.testing.expectEqualStrings("rtt_scrape", rtt_shared.get("mode").?.string);
    try std.testing.expectEqualStrings("s_rtt_up_buf", rtt_shared.get("rtt").?.object.get("buf_symbol").?.string);
    try std.testing.expectEqual(@as(i64, 256), rtt_shared.get("rtt").?.object.get("buf_bytes").?.integer);
}

test "affected tools/eil_harness/build.zig.zon keeps arm_build_dirty=false while enabling all 4 boards and Tier-2" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    const aff = try rv.affected.computeAffected(gpa, arena, io, root, null, &.{"tools/eil_harness/build.zig.zon"});
    try std.testing.expectEqualStrings("scoped", aff.mode);
    try std.testing.expect(!aff.arm_build_dirty);
    try std.testing.expect(aff.eil_harness_dirty);
    try std.testing.expect(aff.ek_ra8d2.run and std.mem.eql(u8, aff.ek_ra8d2.mode, "full"));
    try std.testing.expect(aff.fpb_ra8e1.run and std.mem.eql(u8, aff.fpb_ra8e1.mode, "full"));
    try std.testing.expect(aff.fpb_ra4t1.run and std.mem.eql(u8, aff.fpb_ra4t1.mode, "full"));
    try std.testing.expect(aff.ra8p1.run and std.mem.eql(u8, aff.ra8p1.mode, "full"));
    try std.testing.expectEqual(@as(usize, 4), aff.tier2_suites.len);
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff.tier2_suites, "test-eil-rtos"));
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff.tier2_suites, "test-eil-security"));
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff.tier2_suites, "test-eil-faults"));
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff.tier2_suites, "test-fuzz-regress"));
}

test "affected handles shared tests/eil/ files and fails closed on unrecognized non-skip paths" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    // Shared tests/eil/eil_kit.zig enables all 3 EIL Tier-2 suites without dirtying ARM builds.
    const aff_kit = try rv.affected.computeAffected(gpa, arena, io, root, null, &.{"tests/eil/eil_kit.zig"});
    try std.testing.expectEqualStrings("scoped", aff_kit.mode);
    try std.testing.expect(!aff_kit.arm_build_dirty);
    try std.testing.expectEqual(@as(usize, 3), aff_kit.tier2_suites.len);
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff_kit.tier2_suites, "test-eil-rtos"));
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff_kit.tier2_suites, "test-eil-security"));
    try std.testing.expect(rv.fs_util.sliceContainsStr(aff_kit.tier2_suites, "test-eil-faults"));

    // Known full-prefix paths (just/, scripts/emu/, scripts/ci/) trigger full mode.
    const aff_just = try rv.affected.computeAffected(gpa, arena, io, root, null, &.{"just/eil.just"});
    try std.testing.expectEqualStrings("full", aff_just.mode);
    try std.testing.expect(aff_just.arm_build_dirty);
    try std.testing.expect(aff_just.ek_ra8d2.run and std.mem.eql(u8, aff_just.ek_ra8d2.mode, "full"));

    // Unrecognized non-skip path fails closed to full mode.
    const aff_unknown = try rv.affected.computeAffected(gpa, arena, io, root, null, &.{"misc/untracked_helper.py"});
    try std.testing.expectEqualStrings("full", aff_unknown.mode);
    try std.testing.expect(aff_unknown.arm_build_dirty);
    try std.testing.expect(aff_unknown.eil_harness_dirty);
    try std.testing.expect(aff_unknown.ek_ra8d2.run and std.mem.eql(u8, aff_unknown.ek_ra8d2.mode, "full"));
    try std.testing.expect(aff_unknown.ra8p1.run and std.mem.eql(u8, aff_unknown.ra8p1.mode, "full"));
    try std.testing.expectEqual(@as(usize, 4), aff_unknown.tier2_suites.len);
}

test "affected matches AppNode.extra_sources for both repo-relative and app-relative paths" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/extra_demo/app.zon"),
        ".{ .name = \"extra_demo\", .extra_sources = .{ \"shared/common_glue.c\" }, .aux_srcs = .{ \"aux/sub_helper.zig\" } }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/extra_demo/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .uart_scrape, .expect = \"extra_demo: PASS\", .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    // Repo-relative extra_source match
    const aff_repo = try rv.affected.computeAffected(gpa, arena, io, root, null, &.{"shared/common_glue.c"});
    try std.testing.expectEqualStrings("scoped", aff_repo.mode);
    try std.testing.expect(aff_repo.arm_build_dirty);
    try std.testing.expect(aff_repo.ek_ra8d2.run);
    try std.testing.expectEqual(@as(usize, 1), aff_repo.ek_ra8d2.apps.len);
    try std.testing.expectEqualStrings("extra_demo", aff_repo.ek_ra8d2.apps[0]);

    // App-relative aux_srcs match
    const aff_app = try rv.affected.computeAffected(gpa, arena, io, root, null, &.{"examples/ek_ra8d2/hw_validated/hil/extra_demo/aux/sub_helper.zig"});
    try std.testing.expectEqualStrings("scoped", aff_app.mode);
    try std.testing.expect(aff_app.arm_build_dirty);
    try std.testing.expect(aff_app.ek_ra8d2.run);
    try std.testing.expectEqualStrings("extra_demo", aff_app.ek_ra8d2.apps[0]);
}

test "standalone external repo root verify.zon exports manifest.json without ci/hil-lanes.json" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const repo = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path, "ra8-dap-ereader" });
    try std.Io.Dir.cwd().createDirPath(io, repo);

    const vzon =
        \\.{
        \\    .schema_version = 1,
        \\    .shared = .{
        \\        .lanes = .{"ra8p1"},
        \\        .mode = .alive,
        \\        .elf_rel = "zig-out/bin/ra8_dap_ereader_cpu0_m85.elf",
        \\        .cpu1_elf_rel = "zig-out/bin/ra8_dap_ereader_cpu1_m33.elf",
        \\    },
        \\    .eil = .{
        \\        .device_override = .ra8p1,
        \\        .budgets = .{ .max_virtual_ms = 3000, .max_instructions = 2_000_000 },
        \\    },
        \\}
    ;
    try std.Io.Dir.cwd().writeFile(io, .{
        .sub_path = try std.fs.path.join(arena, &.{ repo, "verify.zon" }),
        .data = vzon,
    });

    var aw: std.Io.Writer.Allocating = .init(alloc);
    defer aw.deinit();
    const n = try rv.manifest.exportManifestJson(alloc, arena, io, repo, .{}, &aw.writer);
    try std.testing.expectEqual(@as(usize, 1), n);
    const json_bytes = aw.written();
    try std.testing.expect(std.mem.indexOf(u8, json_bytes, "zig-out/bin/ra8_dap_ereader_cpu0_m85.elf") != null);
    try std.testing.expect(std.mem.indexOf(u8, json_bytes, "zig-out/bin/ra8_dap_ereader_cpu1_m33.elf") != null);
    try std.testing.expect(std.mem.indexOf(u8, json_bytes, "\"board\": \"ra8p1\"") != null);
}

test "inline-NS TrustZone sets has_ns without ns_elf_rel while separate-NS emits ns_elf_rel" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(alloc);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const repo = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path, "tz_ns_repo" });

    const lanes_json =
        \\{
        \\  "lanes": [
        \\    { "canonical_id": "ek-ra8d2", "app_roots": ["examples/ek_ra8d2"] }
        \\  ]
        \\}
    ;
    try rv.fs_util.writeFile(io, try std.fs.path.join(arena, &.{ repo, "ci/hil-lanes.json" }), lanes_json);

    // Inline-NS app: ns_inline_image = true, no separate .ns spec.
    try rv.fs_util.writeFile(io, try std.fs.path.join(arena, &.{ repo, "examples/ek_ra8d2/tz_inline/app.zon" }),
        \\.{
        \\    .name = "tz_inline",
        \\    .trust_zone = true,
        \\    .ns_inline_image = true,
        \\}
    );
    try rv.fs_util.writeFile(io, try std.fs.path.join(arena, &.{ repo, "examples/ek_ra8d2/tz_inline/verify.zon" }),
        \\.{
        \\    .schema_version = 1,
        \\    .shared = .{ .lanes = .{"ek-ra8d2"}, .mode = .uart_scrape, .expect = "tz_inline: PASS" },
        \\    .eil = .{},
        \\}
    );

    // Separate-NS app: explicit .ns struct => emits zig-out/arm/tz_sep_ns.elf.
    try rv.fs_util.writeFile(io, try std.fs.path.join(arena, &.{ repo, "examples/ek_ra8d2/tz_sep/app.zon" }),
        \\.{
        \\    .name = "tz_sep",
        \\    .trust_zone = true,
        \\    .ns = .{ .sources = .{"ns_main.zig"} },
        \\}
    );
    try rv.fs_util.writeFile(io, try std.fs.path.join(arena, &.{ repo, "examples/ek_ra8d2/tz_sep/verify.zon" }),
        \\.{
        \\    .schema_version = 1,
        \\    .shared = .{ .lanes = .{"ek-ra8d2"}, .mode = .uart_scrape, .expect = "tz_sep: PASS" },
        \\    .eil = .{},
        \\}
    );

    var diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
    const inline_meta = try rv.app_zon.loadAppMeta(
        alloc,
        arena,
        io,
        try std.fs.path.join(arena, &.{ repo, "examples/ek_ra8d2/tz_inline" }),
        "tz_inline",
        &diag,
    );
    try std.testing.expect(inline_meta.has_ns);
    try std.testing.expect(!inline_meta.has_ns_elf);

    const sep_meta = try rv.app_zon.loadAppMeta(
        alloc,
        arena,
        io,
        try std.fs.path.join(arena, &.{ repo, "examples/ek_ra8d2/tz_sep" }),
        "tz_sep",
        &diag,
    );
    try std.testing.expect(sep_meta.has_ns);
    try std.testing.expect(sep_meta.has_ns_elf);

    var aw: std.Io.Writer.Allocating = .init(alloc);
    defer aw.deinit();
    const n = try rv.manifest.exportManifestJson(alloc, arena, io, repo, .{}, &aw.writer);
    try std.testing.expectEqual(@as(usize, 2), n);

    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, aw.written(), .{});
    defer parsed.deinit();
    const cases = parsed.value.object.get("cases").?.array.items;
    var saw_inline = false;
    var saw_sep = false;
    for (cases) |c| {
        const app = c.object.get("app").?.string;
        const ns_rel = c.object.get("ns_elf_rel").?;
        if (std.mem.eql(u8, app, "tz_inline")) {
            saw_inline = true;
            try std.testing.expect(ns_rel == .null);
        } else if (std.mem.eql(u8, app, "tz_sep")) {
            saw_sep = true;
            try std.testing.expectEqualStrings("zig-out/arm/tz_sep_ns.elf", ns_rel.string);
        }
    }
    try std.testing.expect(saw_inline and saw_sep);
}

test "check-parity enforces expect_negative, failure_symbol/heartbeat_only, and disallows active HIL .alive" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fs.path.join(arena, &.{ ".zig-cache/tmp", &tmp.sub_path });
    try rv.fs_util.writeFile(io, try rv.fs_util.joinRel(arena, root, "ci/hil-lanes.json"), sample_hil_lanes_json);

    // 1. uart_scrape without expect_negative -> missing_expect_negative
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/uart_no_neg/app.zon"),
        ".{ .name = \"uart_no_neg\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/uart_no_neg/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .uart_scrape, .expect = \"uart_no_neg: PASS\", .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    // 2. rtt_scrape without expect_negative -> missing_expect_negative
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/rtt_no_neg/app.zon"),
        ".{ .name = \"rtt_no_neg\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/rtt_no_neg/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .rtt_scrape, .expect = \"rtt_no_neg: PASS\", .rtt = .{ .buf_symbol = \"s_rtt_up_buf\", .buf_bytes = 128 }, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    // 3. jlink_memprobe without failure_symbol and without heartbeat_only -> missing_failure_symbol
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/probe_no_fail/app.zon"),
        ".{ .name = \"probe_no_fail\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/probe_no_fail/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .jlink_memprobe, .memprobe = .{ .symbol = \"g_tick\", .min_advance = 3 }, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    // 4. jlink_memprobe with empty failure_symbol -> empty_failure_symbol
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/probe_empty_fail/app.zon"),
        ".{ .name = \"probe_empty_fail\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/probe_empty_fail/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .jlink_memprobe, .memprobe = .{ .symbol = \"g_tick\", .min_advance = 3, .failure_symbol = \"\" }, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    // 5. jlink_memprobe with explicit heartbeat_only = true -> PASS
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/probe_hb_ok/app.zon"),
        ".{ .name = \"probe_hb_ok\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/probe_hb_ok/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .jlink_memprobe, .memprobe = .{ .symbol = \"g_tick\", .min_advance = 3, .heartbeat_only = true }, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    // 6. .mode = .alive in active HIL lane -> disallowed_alive_mode
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/alive_active/app.zon"),
        ".{ .name = \"alive_active\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/alive_active/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .alive, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    // 7. .mode = .alive with valid .exclude -> PASS
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/alive_excl/app.zon"),
        ".{ .name = \"alive_excl\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/alive_excl/verify.zon"),
        ".{ .schema_version = 1, .exclude = .{ .reason = \"Requires external USB host\", .ticket = \"RA8FW-2047\" }, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .alive, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    // 8. uart_scrape with blank entry in expect_negative -> empty_expect_negative
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/uart_blank_neg/app.zon"),
        ".{ .name = \"uart_blank_neg\" }\n",
    );
    try rv.fs_util.writeFile(
        io,
        try rv.fs_util.joinRel(arena, root, "examples/ek_ra8d2/hw_validated/hil/uart_blank_neg/verify.zon"),
        ".{ .schema_version = 1, .shared = .{ .lanes = .{ \"ek-ra8d2\" }, .mode = .uart_scrape, .expect = \"uart_blank_neg: PASS\", .expect_negative = .{ \"FAIL\", \"   \" }, .fixtures = .{ .sw4_profile = \"default\" } } }\n",
    );

    const rep = try rv.parity.checkParity(gpa, arena, io, root, null);
    try std.testing.expect(!rep.ok());

    var saw_uart_neg = false;
    var saw_rtt_neg = false;
    var saw_blank_neg = false;
    var saw_missing_fail_sym = false;
    var saw_empty_fail_sym = false;
    var saw_alive = false;
    var saw_hb_finding = false;
    var saw_excl_finding = false;

    for (rep.findings) |f| {
        if (std.mem.endsWith(u8, f.rel_dir, "/uart_no_neg") and std.mem.eql(u8, f.code, "missing_expect_negative")) saw_uart_neg = true;
        if (std.mem.endsWith(u8, f.rel_dir, "/rtt_no_neg") and std.mem.eql(u8, f.code, "missing_expect_negative")) saw_rtt_neg = true;
        if (std.mem.endsWith(u8, f.rel_dir, "/uart_blank_neg") and std.mem.eql(u8, f.code, "empty_expect_negative")) saw_blank_neg = true;
        if (std.mem.endsWith(u8, f.rel_dir, "/probe_no_fail") and std.mem.eql(u8, f.code, "missing_failure_symbol")) saw_missing_fail_sym = true;
        if (std.mem.endsWith(u8, f.rel_dir, "/probe_empty_fail") and std.mem.eql(u8, f.code, "empty_failure_symbol")) saw_empty_fail_sym = true;
        if (std.mem.endsWith(u8, f.rel_dir, "/alive_active") and std.mem.eql(u8, f.code, "disallowed_alive_mode")) saw_alive = true;
        if (std.mem.endsWith(u8, f.rel_dir, "/probe_hb_ok")) saw_hb_finding = true;
        if (std.mem.endsWith(u8, f.rel_dir, "/alive_excl")) saw_excl_finding = true;
    }

    try std.testing.expect(saw_uart_neg);
    try std.testing.expect(saw_rtt_neg);
    try std.testing.expect(saw_blank_neg);
    try std.testing.expect(saw_missing_fail_sym);
    try std.testing.expect(saw_empty_fail_sym);
    try std.testing.expect(saw_alive);
    try std.testing.expect(!saw_hb_finding);
    try std.testing.expect(!saw_excl_finding);

    // Also verify heartbeat_only round-trips through manifest export-json
    var aw: std.Io.Writer.Allocating = .init(arena);
    _ = try rv.manifest.exportManifestJson(gpa, arena, io, root, .{}, &aw.writer);
    const exported = try aw.toOwnedSlice();
    try std.testing.expect(std.mem.indexOf(u8, exported, "\"heartbeat_only\":true") != null);
}
