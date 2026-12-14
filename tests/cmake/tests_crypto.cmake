# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Tests that must be built against the REAL crypto backend.
#
# The rest of the host build compiles under RA8_OFF_TARGET, where the
# crypto paths are deterministic stand-ins. These targets recompile the same
# sources without that define, which is the only way the production branch is
# ever executed on the host -- so they are exactly the tests that would go
# silently unbuilt if this fragment stopped being included.
#
# Included from tests/CMakeLists.txt. CMake include() is textual within the
# same directory scope, so every variable and target defined here is visible
# to the driver and to the fragments included after it.

# ---------------------------------------------------------------------------
# All C security suites under tests/security/src/ (including
# test_stub_crypto_gate and test_mbedtls_psa_rng) were ported to native Zig
# tests in tests/security/tests/*_test.zig (RA8FW-1571).
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# The RSIP device-security fail-closed contract moved to the Zig unit with
# RA8FW-1064: internal/rsip_devsec.zig's guarded=false path is covered by
# libs/ra8_hal/tests/rsip_devsec_test.zig in the test-zig run, so the
# hand-built test_ra8_rsip_devsec_failclosed target is gone.


