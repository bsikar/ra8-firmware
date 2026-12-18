//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for the root of trust: the image verifier and the
//! anti-rollback counter behind it.
//!
//! `ra8_rot.c` compiled to an empty translation unit unless the app defined
//! `RA8_ENABLE_ROOT_OF_TRUST`, which is how an app that links `ra8_dfu`
//! without `fw_psa_crypto` still linked. A prebuilt archive cannot see an
//! app's compile definitions, so the equivalent here is a separate artifact:
//! only the apps that opt in link it, and they are exactly the apps that
//! already link `fw_psa_crypto` and the RSIP HAL. Apps that do not opt in
//! link nothing new.

pub const antirollback = @import("antirollback_abi");

comptime {
    _ = @import("rot_abi");
    _ = @import("antirollback_abi");
    _ = @import("enc_key_abi");
    _ = @import("dfu_decrypt_abi");
}

test {
    _ = @import("rot");
    _ = @import("antirollback");
    _ = @import("enc_key");
    _ = @import("dfu_decrypt");
}
