// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/fw_if_fs_posix_cases_test.c`.

const std = @import("std");
const builtin = @import("builtin");
const c = @import("misc_part1_test_compat");
const root_tests = @import("fw_if_fs_posix_root_test.zig");

const k_posix_test_work_bytes: usize = 8192;
const k_posix_test_path_bytes: usize = 256;
const k_posix_test_stage_seed: u32 = 0x100;
const k_posix_test_stage_next: u32 = 0x102;
const k_posix_test_file_mode: c.mode_t = 0o600;
const k_posix_test_dir_mode: c.mode_t = 0o700;

const PosixTestWorkspace = extern union {
    alignment: c.max_align_t,
    bytes: [k_posix_test_work_bytes]u8,
};

const PosixBindObservation = struct {
    status: c.ra8_err_t = c.k_ra8_ok,
    cleanup: c.ra8_err_t = c.k_ra8_ok,
    attempted_initialized: bool = false,
    attempted_root_fd: c_int = -1,
    final_initialized: bool = false,
    final_root_fd: c_int = -1,
};

const PosixAliasOpenObservation = struct {
    status: c.ra8_err_t = c.k_ra8_ok,
    cleanup: c.ra8_err_t = c.k_ra8_ok,
    published: bool = false,
    final_fd: c_int = -1,
    before_fd: c_int = -1,
    before_close: c_int = -1,
    after_fd: c_int = -1,
    after_close: c_int = -1,
};

const PosixAliasClassifierVector = struct {
    component: [*:0]const u8,
    target: []const u8,
    initial_alias: c.posix_root_alias_t,
    expected_status: c.ra8_err_t,
    expected_alias: c.posix_root_alias_t,
};

const s_posix_alias_classifier_vectors = [_]PosixAliasClassifierVector{
    .{
        .component = "tmp",
        .target = "private/tmp",
        .initial_alias = c.k_posix_root_alias_var,
        .expected_status = c.k_ra8_ok,
        .expected_alias = c.k_posix_root_alias_tmp,
    },
    .{
        .component = "var",
        .target = "private/var",
        .initial_alias = c.k_posix_root_alias_tmp,
        .expected_status = c.k_ra8_ok,
        .expected_alias = c.k_posix_root_alias_var,
    },
    .{
        .component = "tmp",
        .target = "private/tm",
        .initial_alias = c.k_posix_root_alias_var,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
    .{
        .component = "var",
        .target = "private/va",
        .initial_alias = c.k_posix_root_alias_tmp,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
    .{
        .component = "tmp",
        .target = "private/tmp/",
        .initial_alias = c.k_posix_root_alias_var,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
    .{
        .component = "var",
        .target = "private/var/",
        .initial_alias = c.k_posix_root_alias_tmp,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
    .{
        .component = "tmp",
        .target = "/private/tmp",
        .initial_alias = c.k_posix_root_alias_var,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
    .{
        .component = "var",
        .target = "/private/var",
        .initial_alias = c.k_posix_root_alias_tmp,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
    .{
        .component = "tmp",
        .target = "private/var",
        .initial_alias = c.k_posix_root_alias_var,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
    .{
        .component = "var",
        .target = "private/tmp",
        .initial_alias = c.k_posix_root_alias_tmp,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
    .{
        .component = "ordinary",
        .target = "private/tmp",
        .initial_alias = c.k_posix_root_alias_var,
        .expected_status = c.k_ra8_err_access_denied,
        .expected_alias = c.k_posix_root_alias_none,
    },
};

const PosixSymlinkVector = struct {
    component_name: []const u8,
    symlink_target: [*:0]const u8,
    directory_path: [*:0]const u8,
    intermediate_path: [*:0]const u8,
};

const s_posix_symlink_vectors = [_]PosixSymlinkVector{
    .{ .component_name = "tmp", .symlink_target = "target", .directory_path = "/tmp", .intermediate_path = "/tmp/file" },
    .{ .component_name = "tmp", .symlink_target = "/", .directory_path = "/tmp", .intermediate_path = "/tmp/file" },
    .{ .component_name = "tmp", .symlink_target = "private/tmp", .directory_path = "/tmp", .intermediate_path = "/tmp/file" },
    .{ .component_name = "var", .symlink_target = "target", .directory_path = "/var", .intermediate_path = "/var/file" },
    .{ .component_name = "var", .symlink_target = "/", .directory_path = "/var", .intermediate_path = "/var/file" },
    .{ .component_name = "var", .symlink_target = "private/var", .directory_path = "/var", .intermediate_path = "/var/file" },
    .{ .component_name = "ordinary", .symlink_target = "target", .directory_path = "/ordinary", .intermediate_path = "/ordinary/file" },
};

fn formatPath(out: *[k_posix_test_path_bytes:0]u8, root: [*:0]const u8, suffix: []const u8) !void {
    const slice = std.fmt.bufPrint(out[0 .. k_posix_test_path_bytes - 1], "{s}/{s}", .{
        std.mem.span(root),
        suffix,
    }) catch return error.PathTooLong;
    out[slice.len] = 0;
}

fn checkRootAliasClassifier() !void {
    for (s_posix_alias_classifier_vectors) |vector| {
        var alias: c.posix_root_alias_t = vector.initial_alias;
        const status = c.priv_fs_posix_root_alias_classify(
            vector.component,
            vector.target.ptr,
            vector.target.len,
            &alias,
        );
        try std.testing.expectEqual(vector.expected_status, status);
        try std.testing.expectEqual(vector.expected_alias, alias);
    }
}

fn observeAliasOpen(root_fd: c_int, alias: c.posix_root_alias_t) PosixAliasOpenObservation {
    const before_fd = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const before_close: c_int = if (before_fd >= 0) c.close(before_fd) else -1;
    var alias_fd: c_int = -1;
    var observation: PosixAliasOpenObservation = .{
        .status = c.priv_fs_posix_root_alias_open(root_fd, alias, &alias_fd),
        .cleanup = c.k_ra8_ok,
        .before_fd = before_fd,
        .before_close = before_close,
    };
    observation.published = alias_fd >= 0;
    if (alias_fd >= 0) {
        observation.cleanup = c.priv_fs_posix_close_fd(&alias_fd);
    }
    observation.final_fd = alias_fd;
    observation.after_fd = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    observation.after_close = if (observation.after_fd >= 0) c.close(observation.after_fd) else -1;
    return observation;
}

fn assertAliasResult(
    observation: PosixAliasOpenObservation,
    expected: c.ra8_err_t,
    expected_publication: bool,
) !void {
    try std.testing.expectEqual(expected, observation.status);
    try std.testing.expectEqual(expected_publication, observation.published);
    try std.testing.expectEqual(c.k_ra8_ok, observation.cleanup);
    try std.testing.expectEqual(@as(c_int, -1), observation.final_fd);
    try std.testing.expect(observation.before_fd >= 0);
    try std.testing.expectEqual(@as(c_int, 0), observation.before_close);
    try std.testing.expectEqual(observation.before_fd, observation.after_fd);
    try std.testing.expectEqual(@as(c_int, 0), observation.after_close);
}

fn assertAliasSymlinkRejected(observation: PosixAliasOpenObservation) !void {
    try std.testing.expect(
        observation.status == c.k_ra8_err_access_denied or observation.status == c.k_ra8_err_not_found,
    );
    try std.testing.expect(!observation.published);
    try std.testing.expectEqual(c.k_ra8_ok, observation.cleanup);
    try std.testing.expectEqual(@as(c_int, -1), observation.final_fd);
    try std.testing.expect(observation.before_fd >= 0);
    try std.testing.expectEqual(@as(c_int, 0), observation.before_close);
    try std.testing.expectEqual(observation.before_fd, observation.after_fd);
    try std.testing.expectEqual(@as(c_int, 0), observation.after_close);
}

fn checkAliasParentFailures(root_fd: c_int) !void {
    const missing = observeAliasOpen(root_fd, c.k_posix_root_alias_tmp);
    try std.testing.expectEqual(@as(c_int, 0), c.symlinkat(".", root_fd, "private"));
    const symlinked = observeAliasOpen(root_fd, c.k_posix_root_alias_tmp);
    const remove_private = c.unlinkat(root_fd, "private", 0);

    try std.testing.expectEqual(@as(c_int, 0), remove_private);
    try assertAliasResult(missing, c.k_ra8_err_not_found, false);
    try assertAliasSymlinkRejected(symlinked);
}

fn checkAliasChildFailures(root_fd: c_int) !void {
    try std.testing.expectEqual(@as(c_int, 0), c.mkdirat(root_fd, "private", k_posix_test_dir_mode));
    const missing_tmp = observeAliasOpen(root_fd, c.k_posix_root_alias_tmp);
    const missing_var = observeAliasOpen(root_fd, c.k_posix_root_alias_var);
    try std.testing.expectEqual(@as(c_int, 0), c.symlinkat(".", root_fd, "private/tmp"));
    const symlinked_tmp = observeAliasOpen(root_fd, c.k_posix_root_alias_tmp);
    try std.testing.expectEqual(@as(c_int, 0), c.unlinkat(root_fd, "private/tmp", 0));
    try std.testing.expectEqual(@as(c_int, 0), c.symlinkat(".", root_fd, "private/var"));
    const symlinked_var = observeAliasOpen(root_fd, c.k_posix_root_alias_var);
    const remove_var = c.unlinkat(root_fd, "private/var", 0);
    const remove_private = c.unlinkat(root_fd, "private", c.AT_REMOVEDIR);

    try std.testing.expectEqual(@as(c_int, 0), remove_var);
    try std.testing.expectEqual(@as(c_int, 0), remove_private);
    try assertAliasResult(missing_tmp, c.k_ra8_err_not_found, false);
    try assertAliasResult(missing_var, c.k_ra8_err_not_found, false);
    try assertAliasSymlinkRejected(symlinked_tmp);
    try assertAliasSymlinkRejected(symlinked_var);
}

fn checkAliasSuccesses(root_fd: c_int) !void {
    try std.testing.expectEqual(@as(c_int, 0), c.mkdirat(root_fd, "private", k_posix_test_dir_mode));
    try std.testing.expectEqual(@as(c_int, 0), c.mkdirat(root_fd, "private/tmp", k_posix_test_dir_mode));
    try std.testing.expectEqual(@as(c_int, 0), c.mkdirat(root_fd, "private/var", k_posix_test_dir_mode));
    const opened_tmp = observeAliasOpen(root_fd, c.k_posix_root_alias_tmp);
    const opened_var = observeAliasOpen(root_fd, c.k_posix_root_alias_var);
    const invalid = observeAliasOpen(root_fd, c.k_posix_root_alias_none);
    const remove_var = c.unlinkat(root_fd, "private/var", c.AT_REMOVEDIR);
    const remove_tmp = c.unlinkat(root_fd, "private/tmp", c.AT_REMOVEDIR);
    const remove_private = c.unlinkat(root_fd, "private", c.AT_REMOVEDIR);

    try std.testing.expectEqual(@as(c_int, 0), remove_var);
    try std.testing.expectEqual(@as(c_int, 0), remove_tmp);
    try std.testing.expectEqual(@as(c_int, 0), remove_private);
    try assertAliasResult(opened_tmp, c.k_ra8_ok, true);
    try assertAliasResult(opened_var, c.k_ra8_ok, true);
    try assertAliasResult(invalid, c.k_ra8_err_invalid_arg, false);
}

fn observeBind(path: [*:0]const u8) PosixBindObservation {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_posix_state_t);
    state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = path, .removable_media = false };
    var observation: PosixBindObservation = .{
        .status = c.fw_fs_posix_init(&fs, &state, &cfg),
        .cleanup = c.k_ra8_ok,
    };
    observation.attempted_initialized = state.initialized;
    observation.attempted_root_fd = state.root_fd;
    if (state.initialized) {
        observation.cleanup = c.fw_fs_posix_deinit(&state);
    } else if (state.root_fd >= 0) {
        observation.cleanup = c.priv_fs_posix_close_fd(&state.root_fd);
    }
    observation.final_initialized = state.initialized;
    observation.final_root_fd = state.root_fd;
    return observation;
}

fn assertBindFailure(observation: PosixBindObservation, expected: c.ra8_err_t) !void {
    try std.testing.expectEqual(expected, observation.status);
    try std.testing.expectEqual(c.k_ra8_ok, observation.cleanup);
    try std.testing.expect(!observation.attempted_initialized);
    try std.testing.expectEqual(@as(c_int, -1), observation.attempted_root_fd);
    try std.testing.expect(!observation.final_initialized);
    try std.testing.expectEqual(@as(c_int, -1), observation.final_root_fd);
}

fn checkInitPointerGuards(root: [*:0]const u8) !void {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_posix_state_t);
    state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = root, .removable_media = false };
    const null_root: c.fw_fs_posix_cfg_t = .{ .root_path = null, .removable_media = false };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_posix_init(null, &state, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_posix_init(&fs, null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_posix_init(&fs, &state, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_fs_posix_init(&fs, &state, &null_root));
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(c_int, -1), state.root_fd);
}

fn checkPublicLifecycle(root: [*:0]const u8) !void {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_posix_state_t);
    state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = root, .removable_media = true };
    var caps = std.mem.zeroes(c.fw_fs_caps_t);
    const opened = c.fw_fs_posix_init(&fs, &state, &cfg);
    const initialized = state.initialized;
    const root_fd = state.root_fd;
    const caps_status = c.fw_fs_get_caps(&fs, &caps);
    const duplicate = c.fw_fs_posix_init(&fs, &state, &cfg);
    var closed: c.ra8_err_t = c.k_ra8_ok;
    if (state.initialized) {
        closed = c.fw_fs_posix_deinit(&state);
    }
    const repeated_close = c.fw_fs_posix_deinit(&state);
    const null_close = c.fw_fs_posix_deinit(null);

    try std.testing.expectEqual(c.k_ra8_ok, opened);
    try std.testing.expect(initialized);
    try std.testing.expect(root_fd >= 0);
    try std.testing.expectEqual(c.k_ra8_ok, caps_status);
    try std.testing.expect((caps.flags & @as(u32, c.k_fw_fs_cap_removable_media)) != 0);
    try std.testing.expectEqual(c.k_ra8_err_exists, duplicate);
    try std.testing.expectEqual(c.k_ra8_ok, closed);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, repeated_close);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, null_close);
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(c_int, -1), state.root_fd);
}

fn checkPublicRootFailures(root: [*:0]const u8) !void {
    var missing_path: [k_posix_test_path_bytes:0]u8 = @splat(0);
    var file_path: [k_posix_test_path_bytes:0]u8 = @splat(0);
    try formatPath(&missing_path, root, "missing-root");
    try formatPath(&file_path, root, "file-root");

    const missing = observeBind(&missing_path);
    const fd = c.open(
        &file_path,
        c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC,
        k_posix_test_file_mode,
    );
    const close_result: c_int = if (fd >= 0) c.close(fd) else -1;
    const regular = observeBind(&file_path);
    const removed = c.unlink(&file_path);

    try assertBindFailure(missing, c.k_ra8_err_not_found);
    try std.testing.expect(fd >= 0);
    try std.testing.expectEqual(@as(c_int, 0), close_result);
    try std.testing.expectEqual(@as(c_int, 0), removed);
    try assertBindFailure(regular, c.k_ra8_err_not_found);
}

fn checkSystemRoot(path: [*:0]const u8, canonical: [*:0]const u8) !void {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_posix_state_t);
    state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = path, .removable_media = false };
    const opened = c.fw_fs_posix_init(&fs, &state, &cfg);
    const initialized = state.initialized;
    const opened_fd = state.root_fd;
    var opened_meta = std.mem.zeroes(c.struct_stat);
    var canonical_meta = std.mem.zeroes(c.struct_stat);
    var opened_stat: c_int = -1;
    var canonical_stat: c_int = -1;
    if (comptime builtin.os.tag == .macos) {
        if (state.initialized) {
            opened_stat = c.fstat(state.root_fd, &opened_meta);
            canonical_stat = c.stat(canonical, &canonical_meta);
        }
    }
    var closed: c.ra8_err_t = c.k_ra8_ok;
    if (state.initialized) {
        closed = c.fw_fs_posix_deinit(&state);
    }

    try std.testing.expectEqual(c.k_ra8_ok, opened);
    try std.testing.expect(initialized);
    try std.testing.expect(opened_fd >= 0);
    if (comptime builtin.os.tag == .macos) {
        try std.testing.expectEqual(@as(c_int, 0), opened_stat);
        try std.testing.expectEqual(@as(c_int, 0), canonical_stat);
        try std.testing.expectEqual(canonical_meta.st_dev, opened_meta.st_dev);
        try std.testing.expectEqual(canonical_meta.st_ino, opened_meta.st_ino);
    }
    try std.testing.expectEqual(c.k_ra8_ok, closed);
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(c_int, -1), state.root_fd);
}

fn checkIntermediateComponents(fs: *const c.fw_fs_t, root: [*:0]const u8) !void {
    var link_path: [k_posix_test_path_bytes:0]u8 = @splat(0);
    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    for (s_posix_symlink_vectors) |vector| {
        try formatPath(&link_path, root, vector.component_name);
        try std.testing.expectEqual(@as(c_int, 0), c.symlink(vector.symlink_target, &link_path));
        try std.testing.expectEqual(
            c.k_ra8_err_access_denied,
            c.fw_fs_stat(&fs.names, vector.intermediate_path, &stat),
        );
        var directory = std.mem.zeroes(c.fw_fs_dir_t);
        var directory_work: PosixTestWorkspace = .{ .bytes = @splat(0) };
        try std.testing.expectEqual(
            c.k_ra8_err_access_denied,
            c.fw_fs_dir_open(
                &fs.names,
                vector.directory_path,
                &directory,
                &directory_work.bytes,
                directory_work.bytes.len,
            ),
        );
        try std.testing.expect(!directory.is_open);
        try std.testing.expectEqual(@as(c_int, 0), c.unlink(&link_path));
    }
}

fn checkStageCollision(fs: *const c.fw_fs_t, state: *c.fw_fs_posix_state_t) !void {
    const occupied = [_]u8{ 'b', 'u', 's', 'y' };
    const fd = c.openat(
        state.root_fd,
        "TX000101.TMP",
        c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC,
        k_posix_test_file_mode,
    );
    try std.testing.expect(fd >= 0);
    try std.testing.expectEqual(@as(isize, occupied.len), c.write(fd, &occupied, occupied.len));
    try std.testing.expectEqual(@as(c_int, 0), c.close(fd));

    var work: PosixTestWorkspace = .{ .bytes = @splat(0) };
    var txn = std.mem.zeroes(c.fw_fs_transaction_t);
    state.transaction_id = k_posix_test_stage_seed;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_transaction_begin(
            &fs.transactions,
            "/collision.bin",
            c.k_fw_fs_txn_create_new,
            &txn,
            &work.bytes,
            work.bytes.len,
        ),
    );
    try std.testing.expectEqual(k_posix_test_stage_next, state.transaction_id);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_transaction_abort(&txn));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, "/TX000101.TMP"));
}

fn checkSymlinks(fs: *const c.fw_fs_t, root: [*:0]const u8) !void {
    var link_path: [k_posix_test_path_bytes:0]u8 = @splat(0);
    var target_path: [k_posix_test_path_bytes:0]u8 = @splat(0);
    try formatPath(&link_path, root, "link");
    try formatPath(&target_path, root, "target");

    try std.testing.expectEqual(@as(c_int, 0), c.mkdir(&target_path, k_posix_test_dir_mode));
    try std.testing.expectEqual(@as(c_int, 0), c.symlink("target", &link_path));

    var stat = std.mem.zeroes(c.fw_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_stat(&fs.names, "/link", &stat));
    try std.testing.expect(stat.exists and stat.type == c.k_fw_fs_node_symlink);
    try std.testing.expectEqual(c.k_ra8_err_access_denied, c.fw_fs_stat(&fs.names, "/link/file", &stat));

    var work: PosixTestWorkspace = .{ .bytes = @splat(0) };
    var file = std.mem.zeroes(c.fw_fs_file_t);
    try std.testing.expectEqual(
        c.k_ra8_err_access_denied,
        c.fw_fs_open(&fs.streams, "/link", c.k_fw_fs_open_read, &file, &work.bytes, work.bytes.len),
    );
    try checkIntermediateComponents(fs, root);
    try std.testing.expectEqual(@as(c_int, 0), c.unlink(&link_path));
    try std.testing.expectEqual(@as(c_int, 0), c.rmdir(&target_path));
}

pub fn runCases(fs: *const c.fw_fs_t, state: *c.fw_fs_posix_state_t, root: [*:0]const u8) !void {
    try checkInitPointerGuards(root);
    try checkPublicLifecycle(root);
    try checkPublicRootFailures(root);
    try checkSystemRoot("/tmp", "/private/tmp");
    try checkSystemRoot("/var", "/private/var");
    try checkStageCollision(fs, state);
    try checkRootAliasClassifier();
    try checkAliasParentFailures(state.root_fd);
    try checkAliasChildFailures(state.root_fd);
    try checkAliasSuccesses(state.root_fd);
    try checkSymlinks(fs, root);
    try root_tests.runRoots(root);
}

test "fw_if_fs posix cases" {
    var root: [32:0]u8 = @splat(0);
    const tmpl = "/tmp/fw_fs_case_XXXXXX";
    @memcpy(root[0..tmpl.len], tmpl);
    try std.testing.expect(c.mkdtemp(&root) != null);
    defer _ = c.rmdir(&root);

    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_posix_state_t);
    state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = &root, .removable_media = false };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_init(&fs, &state, &cfg));
    defer _ = c.fw_fs_posix_deinit(&state);

    try runCases(&fs, &state, &root);
}
