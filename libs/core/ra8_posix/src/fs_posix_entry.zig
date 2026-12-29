//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig entry module for the confined POSIX filesystem member.
//! Pulls in temporary C-ABI `compat_exports.zig` for archive linkers (W5C).

const common = @import("fs_posix_common.zig");
const bind = @import("fs_posix_bind.zig");

pub const init = bind.init;
pub const deinit = bind.deinit;
pub const CloseHook = common.CloseHook;
pub const setCloseHook = common.setCloseHook;
pub const closeFd = common.closeFd;
pub const closeFdPreserve = common.closeFdPreserve;
pub const rootAliasClassify = common.rootAliasClassify;
pub const rootAliasOpen = common.rootAliasOpen;
pub const setTestDirectoryReader = common.setTestDirectoryReader;
