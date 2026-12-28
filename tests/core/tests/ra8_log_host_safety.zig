// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fw_core = @import("fw_core");

test "unbound hosted logger drops without ITM access" {
    _ = std;
    fw_core.log.setByteSink(null, null);
    fw_core.log.init();
    fw_core.log.emitError("HOST", "plain");
    fw_core.log.emitWarnVal("HOST", "valued", 1);
}
