//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

test "FsService normalizes standard mounts and blocks all path-traversal adversarial inputs" {
    var fs = os.FsService.init(true);

    const r1 = try fs.resolve(.{ .first_party_app = "reader" }, "/books//scifi/dune.epub", .read);
    try testing.expectEqual(os.MountKind.books, r1.mount);
    try testing.expectEqualStrings("/books/scifi/dune.epub", r1.path());

    const r2 = try fs.resolve(.{ .first_party_app = "camera" }, "/DCIM/RA8CAM/IMG_0001.JPG", .create);
    try testing.expectEqual(os.MountKind.camera, r2.mount);

    // Adversarial traversal, NUL, backslash, relative, percent-encoded dots, unknown root.
    const bad_paths = [_][]const u8{
        "",
        "books/dune.epub",
        "/books/../state/keys",
        "/books/./dune.epub",
        "/books/sub/../../state/secret",
        "/books/%2e%2e/state/secret",
        "/books/dune.epub\x00.txt",
        "/books\\..\\state",
        "/books/\x07bell",
        "/etc/passwd",
    };
    for (bad_paths) |p| {
        const res = fs.resolve(.system, p, .read);
        try testing.expect(std.meta.isError(res));
    }
}

test "FsService jails .fwapp strictly by capability bitmask and app_id" {
    var fs = os.FsService.init(true);

    const no_storage = os.CallerPrincipal{ .fwapp_sandbox = .{
        .app_id = "chess",
        .caps = .{ .display = true, .input = true, .storage_app_dir = false },
    } };
    try testing.expectError(os.FsError.PermissionDenied, fs.resolve(no_storage, "/fwapps/data/chess/save.bin", .read));

    const chess = os.CallerPrincipal{ .fwapp_sandbox = .{
        .app_id = "chess",
        .caps = .{ .display = true, .input = true, .storage_app_dir = true },
    } };
    // Allowed inside its own `/fwapps/data/chess` and `/tmp/chess` directories.
    const own = try fs.resolve(chess, "/fwapps/data/chess/board.sav", .write);
    try testing.expectEqualStrings("/fwapps/data/chess/board.sav", own.path());
    const tmp = try fs.resolve(chess, "/tmp/chess/cache.tmp", .create);
    try testing.expectEqualStrings("/tmp/chess/cache.tmp", tmp.path());

    // Blocked from prefix-spoofed sibling (`chess2`), other apps, `/books`, `/music`, `/state`!
    try testing.expectError(os.FsError.PermissionDenied, fs.resolve(chess, "/fwapps/data/chess2/save.bin", .read));
    try testing.expectError(os.FsError.PermissionDenied, fs.resolve(chess, "/fwapps/data/sudoku/save.bin", .read));
    try testing.expectError(os.FsError.PermissionDenied, fs.resolve(chess, "/books/dune.epub", .read));
    try testing.expectError(os.FsError.PermissionDenied, fs.resolve(chess, "/music/track.flac", .read));
    try testing.expectError(os.FsError.PermissionDenied, fs.resolve(chess, "/state/settings.bin", .read));

    // Invalid app_id with traversal chars rejected.
    const bad_id = os.CallerPrincipal{ .fwapp_sandbox = .{
        .app_id = "../root",
        .caps = .{ .storage_app_dir = true },
    } };
    try testing.expectError(os.FsError.InvalidAppId, fs.resolve(bad_id, "/fwapps/data/x", .read));
}

test "FsService safe SD hot-eject invalidates stale handles, emits bus event, and blocks USB-MSC writes" {
    var bus = os.ServiceBus.init();
    var fs = os.FsService.init(false);

    // SD unmounted blocks /books but still allows internal NOR /state and /tmp.
    try testing.expectError(os.FsError.MediaNotMounted, fs.resolve(.{ .first_party_app = "reader" }, "/books/a.epub", .read));
    const st = try fs.resolve(.system, "/state/os.kv", .write);
    try testing.expectEqual(os.MountKind.state, st.mount);

    // Mount SD -> emits storage_changed event and opens handle cleanly.
    fs.notifySdMounted(65536, 40000, &bus);
    try testing.expectEqual(@as(usize, 1), bus.pendingCount());
    _ = bus.drain();

    const book_handle = try fs.resolve(.{ .first_party_app = "reader" }, "/books/a.epub", .read);
    try fs.validateHandle(&book_handle);

    // USB-MSC lock blocks SD writes while permitting reads.
    fs.setUsbMscLock(true);
    try testing.expectError(os.FsError.PermissionDenied, fs.resolve(.{ .first_party_app = "reader" }, "/books/new.epub", .create));
    _ = try fs.resolve(.{ .first_party_app = "reader" }, "/books/a.epub", .read);

    // Hot-eject SD -> publishes unmount event, invalidates handle, and keeps invalid even after re-insert!
    fs.notifySdRemoved(&bus);
    try testing.expectEqual(@as(usize, 1), bus.pendingCount());
    const ev = bus.pop().?;
    try testing.expect(!ev.storage_changed.sd_mounted);
    try testing.expectError(os.FsError.MediaNotMounted, fs.validateHandle(&book_handle));

    fs.notifySdMounted(65536, 40000, null);
    try testing.expectError(os.FsError.StaleHandle, fs.validateHandle(&book_handle));
}
