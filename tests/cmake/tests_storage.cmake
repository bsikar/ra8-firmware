# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Storage tests that link a standalone subset rather than ra8_core_hal.
#
# exFAT links the Zig ra8_fs archive (no ra8_core_hal means no ra8_time weak-extern,
# so it builds on macOS and Linux alike); the cache-store pair builds its own
# sources plus the vendored LevelX NOR driver. Each also owns a fixture or a
# custom command, which is why none of them can come from the auto-glob.
#
# Included from tests/CMakeLists.txt. CMake include() is textual within the
# same directory scope, so every variable and target defined here is visible
# to the driver and to the fragments included after it.

# ---------------------------------------------------------------------------
# exFAT host test (read support and the leading-slash open regression).
# Standalone: links ONLY ra8_fs_fat.c (no ra8_core_hal -> no ra8_time
# weak-extern), so it builds and runs on macOS and Linux alike. The fixture
# is a tiny real exFAT image checked in gzipped; it is decompressed to the
# build dir at build time and its path injected via RA8_EXFAT_FIXTURE.
# ---------------------------------------------------------------------------
set(RA8_EXFAT_FIXTURE_GZ ${CMAKE_CURRENT_SOURCE_DIR}/fixtures/ra8_fs/exfat_small.img.gz)
set(RA8_EXFAT_FIXTURE_IMG ${CMAKE_CURRENT_BINARY_DIR}/exfat_small.img)
add_custom_command(
  OUTPUT ${RA8_EXFAT_FIXTURE_IMG}
  COMMAND bash -c "gunzip -c '${RA8_EXFAT_FIXTURE_GZ}' > '${RA8_EXFAT_FIXTURE_IMG}'"
  DEPENDS ${RA8_EXFAT_FIXTURE_GZ}
  COMMENT "Decompressing exFAT test fixture"
  VERBATIM
)
add_custom_target(
  ra8_exfat_fixture
  DEPENDS ${RA8_EXFAT_FIXTURE_IMG}
  COMMENT "Materialising the exFAT test fixture image"
)
# ra8_fs_fat.c was split into ra8_fs_fat*.c TUs for the 1000-line file-size cap;
# glob them all so this standalone test still links the whole FAT driver (and
# only the FAT driver -- no ra8_core_hal -> no ra8_time weak-extern).
#
# The UTF codec is Zig now (RA8FW-747) and comes from the ra8_fs archive.
add_executable(test_ra8_fs_exfat ${CMAKE_CURRENT_SOURCE_DIR}/host/src/exfat_fs_test.c)
add_dependencies(test_ra8_fs_exfat ra8_exfat_fixture)
# The library lock left ra8_fs_fat_lock.c for the ra8_fs archive (RA8FW-724).
target_link_libraries(test_ra8_fs_exfat PRIVATE ra8_zig::ra8_fs)
target_compile_options(test_ra8_fs_exfat PRIVATE -Wall -Wextra)
target_include_directories(
  test_ra8_fs_exfat
  PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/support/inc
          ${FW_ROOT}/libs/ra8_fs/inc
          ${FW_ROOT}/libs/ra8_core/inc
          ${FW_ROOT}/soc/ra8/inc
          ${FW_ROOT}/libs/ra8_hal/inc
)
target_compile_definitions(test_ra8_fs_exfat PRIVATE RA8_EXFAT_FIXTURE="${RA8_EXFAT_FIXTURE_IMG}")
add_test(NAME test_ra8_fs_exfat COMMAND test_ra8_fs_exfat)

# ---------------------------------------------------------------------------
# test_ra8_cache_store: persistent key->blob cache over LevelX standalone.
# Builds ra8_cache_store's own sources plus the vendored LevelX NOR sources
# (LX_STANDALONE_ENABLE, no ThreadX) and the RAM NOR fake. ra8_core_hal
# supplies ra8_log / ra8_err / ra8_vsource. LevelX is SOUP (the upstream tarball
# pinned in build.zig.zon), so compile it -w.
# ---------------------------------------------------------------------------
# Fully migrated (zig epic): ra8_cache_store has no C sources left. Both
# halves, the runtime path and the mount / recovery path, are the Zig archive
# ra8_zig::ra8_cache_store registered in zig_libraries.cmake, so there is no
# source glob for this library any more.
include(${FW_ROOT}/cmake/zig_package.cmake)
ra8_zig_package_dir(levelx _ra8_levelx_dir)
file(GLOB RA8_LEVELX_NOR_STANDALONE CONFIGURE_DEPENDS ${_ra8_levelx_dir}/common/src/lx_nor_*.c)
# Drop the upstream NOR simulator: this test supplies its own RAM NOR driver.
list(
  FILTER
  RA8_LEVELX_NOR_STANDALONE
  EXCLUDE
  REGEX
  ".*/lx_nor_flash_simulator\\.c$"
)
add_executable(
  test_ra8_cache_store
  ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_ra8_cache_store.c ${RA8_LEVELX_NOR_STANDALONE}
  ${CMAKE_CURRENT_SOURCE_DIR}/mocks/src/lx_nor_fake_ram.c $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_ra8_cache_store PROPERTIES LINKER_LANGUAGE CXX)
target_link_libraries(test_ra8_cache_store PRIVATE ra8_zig::ra8_cache_store)
target_compile_definitions(test_ra8_cache_store PRIVATE LX_STANDALONE_ENABLE)
target_compile_options(test_ra8_cache_store PRIVATE -Wall -Wextra)
target_include_directories(
  test_ra8_cache_store
  PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS}
          ${FW_ROOT}/libs/ra8_cache_store/inc
          ${FW_ROOT}/libs/ra8_cache_store/src
          ${FW_ROOT}/libs/ra8_core/inc
          ${FW_ROOT}/soc/ra8/inc
          ${FW_ROOT}/libs/ra8_hal/inc
          ${FW_ROOT}/libs/ra8_mem/inc
          ${_ra8_levelx_dir}/common/inc
          ${CMAKE_CURRENT_SOURCE_DIR}/mocks/inc
)
add_test(NAME test_ra8_cache_store COMMAND test_ra8_cache_store)

# ---------------------------------------------------------------------------
# test_lx_fs_backend: the LevelX -> ra8_fs block-device backend that the
# threadx_fs_demo / threadx_fs_levelx_demo HIL apps mount through. Compiles the
# REAL vendored LevelX NOR core (LX_STANDALONE_ENABLE, no ThreadX) over the RAM
# NOR fake plus the port shim under test (port/levelx/src/lx_fs_backend.c);
# ra8_fs and ra8_log come from the shared ra8_core_hal objects -- so the host
# runs the demos' whole storage stack minus only the xSPI silicon. Registered
# by hand (vendored LevelX + the fake driver put it outside the ra8_add_test()
# auto-glob).
# ---------------------------------------------------------------------------
ra8_add_zig_library(
  NAME
  ra8_lx_fs_backend
  ZIG_ROOT
  ${FW_ROOT}/port/levelx
  LIBRARY_NAME
  ra8_lx_fs_backend
  ZIG_OPTIONS
  -Dstandalone=true
  -Dlevelx-root=${_ra8_levelx_dir}
)

add_executable(
  test_lx_fs_backend
  ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_lx_fs_backend.c ${RA8_LEVELX_NOR_STANDALONE}
  ${CMAKE_CURRENT_SOURCE_DIR}/mocks/src/lx_nor_fake_ram.c $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_lx_fs_backend PROPERTIES LINKER_LANGUAGE CXX)
target_compile_definitions(test_lx_fs_backend PRIVATE LX_STANDALONE_ENABLE)
target_compile_options(test_lx_fs_backend PRIVATE -Wall -Wextra)
target_include_directories(
  test_lx_fs_backend
  PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS}
          ${FW_ROOT}/port/levelx/inc
          ${FW_ROOT}/libs/ra8_fs/inc
          ${FW_ROOT}/libs/ra8_core/inc
          ${FW_ROOT}/soc/ra8/inc
          ${FW_ROOT}/libs/ra8_hal/inc
          ${_ra8_levelx_dir}/common/inc
          ${CMAKE_CURRENT_SOURCE_DIR}/mocks/inc
)
target_link_libraries(test_lx_fs_backend PRIVATE ra8_zig::ra8_lx_fs_backend)
add_test(NAME test_lx_fs_backend COMMAND test_lx_fs_backend)

# ---------------------------------------------------------------------------
# test_lx_fs_vfs_e2e: the full on-device storage path in one binary -- RAM NOR
# fake -> vendored LevelX (LX_STANDALONE_ENABLE) -> port/levelx lx_fs_backend
# -> first-party ra8_fs FAT12 -> ra8_io_vfs named mount -> the fw_if_fs_ra8_vfs
# adapter -> the portable fw_if_fs_* reader surface (mkdir, create, byte-exact
# read-back, stat, listdir, directory cursor, space, staged transaction publish
# and abort, unlink/rmdir, clean unmount). The middle layers have their own
# focused tests; this one connects the far ends, the composition root the
# reader binds. LevelX and the fake driver put it outside the ra8_add_test()
# auto-glob.
# ---------------------------------------------------------------------------
add_executable(
  test_lx_fs_vfs_e2e
  ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_lx_fs_vfs_e2e.c ${RA8_LEVELX_NOR_STANDALONE}
  ${CMAKE_CURRENT_SOURCE_DIR}/mocks/src/lx_nor_fake_ram.c $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_lx_fs_vfs_e2e PROPERTIES LINKER_LANGUAGE CXX)
target_compile_definitions(test_lx_fs_vfs_e2e PRIVATE LX_STANDALONE_ENABLE)
target_compile_options(test_lx_fs_vfs_e2e PRIVATE -Wall -Wextra)
target_include_directories(
  test_lx_fs_vfs_e2e
  PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS}
          ${FW_ROOT}/port/levelx/inc
          ${FW_ROOT}/libs/ra8_fs/inc
          ${FW_ROOT}/libs/ra8_io/inc
          ${FW_ROOT}/libs/if/inc
          ${FW_ROOT}/libs/if_ra8_vfs/inc
          ${FW_ROOT}/libs/ra8_core/inc
          ${FW_ROOT}/soc/ra8/inc
          ${FW_ROOT}/libs/ra8_hal/inc
          ${_ra8_levelx_dir}/common/inc
          ${CMAKE_CURRENT_SOURCE_DIR}/mocks/inc
)
target_link_libraries(test_lx_fs_vfs_e2e PRIVATE ra8_zig::ra8_lx_fs_backend)
add_test(NAME test_lx_fs_vfs_e2e COMMAND test_lx_fs_vfs_e2e)

# ---------------------------------------------------------------------------
# test_vfs_port_demo_consumer: the vfs_port_demo example's binding legs on the
# host, RA8FW-1009's consumer leg. The board app stands up a RAM block device,
# formats it FAT12, mounts it as the ra8_io_vfs name `ram` and binds it into
# the fw_if_fs_ra8_vfs adapter; this test walks the same seven legs (caps
# honesty, round trip, directory cursor, staged create_new publish + refusal,
# traversal guard, clean unwind) byte for byte, so every binding path the app
# runs is asserted where CI can see it. The demo's constants are mirrored on
# purpose: it is the binding recipe. Registered by hand like the e2e above so
# it can carry the ra8_core_hal objects the Zig-backed chain resolves through.
# ---------------------------------------------------------------------------
add_executable(
  test_vfs_port_demo_consumer ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_vfs_port_demo_consumer.c
                              $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_vfs_port_demo_consumer PROPERTIES LINKER_LANGUAGE CXX)
target_compile_options(test_vfs_port_demo_consumer PRIVATE -Wall -Wextra)
target_include_directories(
  test_vfs_port_demo_consumer
  PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS}
          ${FW_ROOT}/libs/ra8_fs/inc
          ${FW_ROOT}/libs/ra8_io/inc
          ${FW_ROOT}/libs/if/inc
          ${FW_ROOT}/libs/if_ra8_vfs/inc
          ${FW_ROOT}/libs/ra8_core/inc
          ${FW_ROOT}/soc/ra8/inc
          ${FW_ROOT}/libs/ra8_hal/inc
)
add_test(NAME test_vfs_port_demo_consumer COMMAND test_vfs_port_demo_consumer)

# ---------------------------------------------------------------------------
# test_cache_store_demo: the ra8_cache_store_demo example core on the host.
# Compiles the SAME demo core (cache_store_demo.c) and RAM NOR driver
# (lx_nor_ram.c) the ARM example runs, so the host test and the ra8_emulator gate
# exercise byte-identical logic. Links the same Zig cache-store
# archive and reuses the LevelX-standalone sources globbed above; ra8_core_hal supplies ra8_log /
# ra8_err / ra8_check. The example sources live under examples/ (outside the
# coverage filter), so they add no per-file coverage-floor obligation.
# ---------------------------------------------------------------------------
set(RCS_DEMO_DIR ${FW_ROOT}/examples/ek_ra8d2/hw_validated/hil/ra8_cache_store_demo)
find_program(ZIG_EXECUTABLE NAMES zig)
if(NOT ZIG_EXECUTABLE)
  message(FATAL_ERROR "test_cache_store_demo: zig binary not found on PATH")
endif()
set(_rcs_demo_zig_dir "${CMAKE_CURRENT_BINARY_DIR}/zig/ra8_cache_store_demo")
set(_rcs_demo_zig_obj "${_rcs_demo_zig_dir}/cache_store_demo.o")
add_custom_command(
  OUTPUT "${_rcs_demo_zig_obj}"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${_rcs_demo_zig_dir}"
  COMMAND
    ${ZIG_EXECUTABLE} build-obj -O Debug -fno-unwind-tables
    "${RCS_DEMO_DIR}/src/cache_store_demo.zig" --cache-dir "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache"
    "-femit-bin=${_rcs_demo_zig_obj}"
  DEPENDS "${RCS_DEMO_DIR}/src/cache_store_demo.zig" "${RCS_DEMO_DIR}/src/lx_nor_ram.zig"
  COMMENT "Building Zig cache_store_demo + lx_nor_ram host object"
  VERBATIM
)
set_source_files_properties("${_rcs_demo_zig_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
add_executable(
  test_cache_store_demo
  ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_cache_store_demo.c ${_rcs_demo_zig_obj}
  ${RA8_LEVELX_NOR_STANDALONE} $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_cache_store_demo PROPERTIES LINKER_LANGUAGE CXX)
target_link_libraries(test_cache_store_demo PRIVATE ra8_zig::ra8_cache_store)
target_compile_definitions(test_cache_store_demo PRIVATE LX_STANDALONE_ENABLE)
target_compile_options(test_cache_store_demo PRIVATE -Wall -Wextra)
target_include_directories(
  test_cache_store_demo
  PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS}
          # Cache-store demo specifics: the example core, the cache-store library
          # (public + private for MC/DC access) and the standalone LevelX headers.
          ${RCS_DEMO_DIR}/inc
          ${FW_ROOT}/libs/ra8_cache_store/inc
          ${FW_ROOT}/libs/ra8_cache_store/src
          ${_ra8_levelx_dir}/common/inc
          # This is the FIRST test to pull examples/ .c sources (cache_store_demo.c,
          # lx_nor_ram.c) into the tidy compile_commands.json. clang-tidy lints every
          # examples/<app> dir; an app not in the DB has its command INTERPOLATED from
          # the nearest DB entry, and these examples/ entries become that neighbour for
          # the other example apps. Give them the same broad first-party include set
          # ra8_add_test() uses so an interpolated app (audio_loopback -> ra8_board...,
          # threadx_nimble_peripheral -> port/nimble, ...) still resolves its headers
          # instead of a clang-diagnostic-error. The extra dirs are harmless to the
          # actual test build.
          ${FW_ROOT}/libs/ra8_core/inc
          ${FW_ROOT}/soc/ra8/inc
          ${FW_ROOT}/libs/ra8_hal/inc
          ${FW_ROOT}/libs/ra8_net_pal/inc
          ${FW_ROOT}/libs/ra8_modem_at/inc
          ${FW_ROOT}/libs/ra8_usb_pal/inc
          ${FW_ROOT}/libs/ra8_fs/inc
          ${FW_ROOT}/libs/ra8_io/inc
          ${FW_ROOT}/apps/shared_libs/compress/inc
          ${FW_ROOT}/libs/ra8_ftl/inc
          ${FW_ROOT}/libs/ra8_mem/inc
          ${FW_ROOT}/libs/ra8_sdmmc_spi/inc
          ${FW_ROOT}/libs/ra8_sdfont/inc
          ${FW_ROOT}/libs/ra8_gfx/inc
          ${FW_ROOT}/libs/ra8_ui/inc
          ${FW_ROOT}/libs/ra8_keyboard/inc
          ${FW_ROOT}/libs/ra8_box/inc
          ${FW_ROOT}/apps/shared_libs/book/inc
          ${FW_ROOT}/apps/shared_libs/rabook_compile/inc
          ${FW_ROOT}/apps/shared_libs/rabook_import/inc
          ${FW_ROOT}/libs/ra8_batt/inc
          ${FW_ROOT}/libs/ra8_widget/inc
          ${FW_ROOT}/libs/ra8_app/inc
          ${FW_ROOT}/libs/ra8_tls/inc
          ${FW_ROOT}/libs/ra8_nsc/inc
          ${FW_ROOT}/libs/ra8_ota/inc
          ${FW_ROOT}/libs/ra8_dfu/inc
          ${FW_ROOT}/libs/ra8_display_pal/inc
          ${FW_ROOT}/libs/ra8_power_profile/inc
          ${FW_ROOT}/apps/shared_libs/epub/inc
          ${FW_ROOT}/apps/shared_libs/comic/inc
          ${FW_ROOT}/apps/shared_libs/unarch/inc
          ${FW_ROOT}/apps/shared_libs/reflow/inc
          ${FW_ROOT}/apps/shared_libs/webp/inc
          ${FW_ROOT}/libs/ra8_touch_cal/inc
          ${FW_ROOT}/libs/ra8_epd_cal/inc
          ${FW_ROOT}/libs/ra8_mpu/inc
          ${FW_ROOT}/libs/ra8_psa_crypto/inc
          ${FW_ROOT}/libs/ra8_wdt_supervisor/inc
          ${FW_ROOT}/libs/ra8_board_ek_ra8d2/inc
          ${FW_ROOT}/libs/ra8_lsm6dso/inc
          ${FW_ROOT}/libs/ra8_tz_secure_boot/inc
          ${FW_ROOT}/port/threadx/inc
          ${FW_ROOT}/apps/shared_libs/third_party/miniz
          ${FW_ROOT}/apps/shared_libs/third_party/stb
          ${FW_ROOT}/libs/ra8_secure_app/inc
)
add_test(NAME test_cache_store_demo COMMAND test_cache_store_demo)
