//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root of `libra8_hal.a`. It exports nothing itself: each HAL unit
//! lives in `src/<unit>.zig` and is compiled as its own archive member
//! (RA8FW-542), so the linker pulls in only the units an image references,
//! along with only their log strings.
