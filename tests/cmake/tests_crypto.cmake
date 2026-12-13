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

include(${FW_ROOT}/cmake/tf_psa_crypto.cmake)
ra8_tf_psa_crypto_paths(_RA8_TFPSA_KAT)

# ---------------------------------------------------------------------------
# T5-04: real-backend crypto known-answer test. The rest of the host build
# compiles ra8_psa_crypto.c under RA8_OFF_TARGET (a deterministic AES-GCM
# stand-in + an HMAC-tautology ECDSA "verify"), so the AEAD / signature paths
# are never checked against a real cipher. This target links the vendored
# TF-PSA-Crypto library directly -- the exact psa_* primitives the production
# !RA8_OFF_TARGET path calls -- and pins them to NIST/RFC vectors. It is a
# self-contained executable (no ra8_core_hal, no fake). TF-PSA-Crypto is SOUP:
# compile it -fno-strict-aliasing like the other vendored trees; it is pinned
# in build.zig.zon and lives in the Zig package cache, outside the tree. The
# source set and include trees come from cmake/tf_psa_crypto.cmake, the same
# recipe every on-target secure-boot image uses; this host build alone keeps
# the upstream default crypto config.
add_library(ra8_tfpsa_host_kat OBJECT ${_RA8_TFPSA_KAT_SOURCES})
target_include_directories(ra8_tfpsa_host_kat PRIVATE ${_RA8_TFPSA_KAT_INCLUDE_DIRS})
# No warning suppression: this OBJECT library never had a warning profile to
# suppress. Its only compile options are the ones on this line, so -Wall is off
# and neither -Wattributes nor -Wredundant-decls is ever enabled. Compiling all
# 77 tf-psa-crypto TUs with -Wno-error, -Wno-attributes and -Wno-redundant-decls
# removed emits nothing at all under gcc 14.2.0 or clang 18, so all three were
# masking nothing and are deleted. -fno-strict-aliasing stays: it changes code
# generation, not diagnostics.
target_compile_options(ra8_tfpsa_host_kat PRIVATE -fno-strict-aliasing)
if(EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_psa_real_kat.c)
add_executable(
  test_psa_real_kat ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_psa_real_kat.c
                    $<TARGET_OBJECTS:ra8_tfpsa_host_kat>
)
target_include_directories(
  test_psa_real_kat PRIVATE ${_RA8_TFPSA_KAT_INCLUDE_DIRS} ${RA8_TEST_SHARED_INCLUDE_DIRS}
                            ${FW_ROOT}/libs/ra8_core/inc
)
target_compile_options(test_psa_real_kat PRIVATE -Wall -Wextra -Werror)
add_test(NAME test_psa_real_kat COMMAND test_psa_real_kat)
endif()

if(REFLOW_USE_LITEHTML AND EXISTS ${CMAKE_CURRENT_SOURCE_DIR}/../apps/shared_libs/reflow/tests/src/test_reflow_v2.cpp)
  add_executable(
    test_reflow_v2
    ${CMAKE_CURRENT_SOURCE_DIR}/../apps/shared_libs/reflow/tests/src/test_reflow_v2.cpp
    $<TARGET_OBJECTS:ra8_core_hal>
  )
  set_target_properties(test_reflow_v2 PROPERTIES LINKER_LANGUAGE CXX)
  target_compile_options(test_reflow_v2 PRIVATE -Wall -Wextra)
  target_compile_features(test_reflow_v2 PRIVATE cxx_std_17)
  target_include_directories(
    test_reflow_v2
    PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS}
            ${FW_ROOT}/libs/ra8_core/inc
            ${FW_ROOT}/apps/shared_libs/reflow/inc
            ${FW_ROOT}/libs/ra8_mem/inc
            ${FW_ROOT}/apps/shared_libs/third_party/litehtml/include
            ${FW_ROOT}/apps/shared_libs/third_party/stb
            ${CMAKE_CURRENT_SOURCE_DIR}/mocks/inc
  )
  target_link_libraries(test_reflow_v2 PRIVATE litehtml gumbo)
  add_test(NAME test_reflow_v2 COMMAND test_reflow_v2)
endif()
