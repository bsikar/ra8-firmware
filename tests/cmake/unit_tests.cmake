# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# ra8_add_test(), and the auto-glob that registers one executable per
# tests/src/test_*.c.
#
# Everything registered here builds with the standard host profile. A test
# needing anything else -- a device gate, a real crypto backend, C++, or a
# standalone library subset -- is defined in one of the tests_*.cmake
# fragments and REMOVE_ITEM-ed from the glob above.
#
# Included from tests/CMakeLists.txt. CMake include() is textual within the
# same directory scope, so every variable and target defined here is visible
# to the driver and to the fragments included after it.

# Enable ctest so `cmake --build . --target test` and bash helpers work.
enable_testing()

# ---------------------------------------------------------------------------
# Unit tests -- one executable per test_*.c file. Each test links
# against the ra8_core_hal OBJECT library and runs standalone.
# ---------------------------------------------------------------------------

# Declare one host unit-test executable.
#
# Builds <name> from <name>.c linked against the ra8_core_hal OBJECT
# library, applies the host warning profile, and registers it with ctest.
#
#   name                       test basename, without the .c suffix
set(RA8_TEST_SHARED_INCLUDE_DIRS
    ${CMAKE_CURRENT_SOURCE_DIR}/fixtures/inc ${CMAKE_CURRENT_SOURCE_DIR}/mocks/inc
    ${CMAKE_CURRENT_SOURCE_DIR}/support/inc
)

# ra8_add_test: create and register one standalone host test executable.
function(ra8_add_test name src_file)
  get_filename_component(_ra8_test_src_dir "${src_file}" DIRECTORY)
  get_filename_component(_ra8_test_src_leaf "${_ra8_test_src_dir}" NAME)
  get_filename_component(_ra8_test_unit_dir "${_ra8_test_src_dir}" DIRECTORY)
  set(_ra8_test_include_dirs ${RA8_TEST_SHARED_INCLUDE_DIRS})
  if(_ra8_test_src_leaf STREQUAL "src" AND IS_DIRECTORY "${_ra8_test_unit_dir}/inc")
    list(APPEND _ra8_test_include_dirs "${_ra8_test_unit_dir}/inc")
  endif()

  if(name STREQUAL "test_comic_cbt")
    list(APPEND _ra8_test_include_dirs ${FW_ROOT}/apps/shared_libs/unarch/tests/inc)
  elseif(name STREQUAL "test_rabook_import_streamed" OR name STREQUAL "test_rabook_import_m33")
    list(APPEND _ra8_test_include_dirs ${FW_ROOT}/apps/shared_libs/rabook_compile/tests/inc)
  elseif(name STREQUAL "test_ra8_mkbookimg_names")
    list(APPEND _ra8_test_include_dirs ${FW_ROOT}/tools/mkbookimg/inc)
  elseif(name STREQUAL "test_ereader_pageturn")
    list(APPEND _ra8_test_include_dirs ${FW_ROOT}/examples/ek_ra8d2/hw_validated/hil/ereader_ui/inc)
  elseif(name STREQUAL "test_ereader_panel" OR name STREQUAL "test_ereader_lowpower")
    list(APPEND _ra8_test_include_dirs ${FW_ROOT}/apps/board/stand_alone/ereader/inc)
  elseif(name STREQUAL "test_ra8_shelf_classify" OR name STREQUAL "test_app_ereader_shelf_comic")
    list(APPEND _ra8_test_include_dirs
         ${FW_ROOT}/examples/ek_ra8d2/hil_needs_revalidation/ereader_shelf/inc
    )
  elseif(name STREQUAL "test_app_ereader_manga" OR name STREQUAL "test_app_ereader_manga_translate")
    list(APPEND _ra8_test_include_dirs ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_manga/inc)
  elseif(name STREQUAL "test_app_translate_eval_e2e")
    list(APPEND _ra8_test_include_dirs
         ${FW_ROOT}/examples/ek_ra8d2/hw_pending/translate_eval_e2e/inc
    )
  elseif(name STREQUAL "test_app_usb_printer_vendor")
    list(APPEND _ra8_test_include_dirs
         ${FW_ROOT}/examples/ek_ra8d2/hw_pending/manual/usb_printer_vendor/inc
    )
  elseif(name STREQUAL "test_ra8p1_ereader_budget")
    list(APPEND _ra8_test_include_dirs ${FW_ROOT}/libs/ra8_board_ra8p1/inc)
  elseif(name STREQUAL "test_ra8_usb_role_flip")
    list(APPEND _ra8_test_include_dirs
         ${FW_ROOT}/examples/ek_ra8d2/hw_pending/usb_role_flip/inc
         ${FW_ROOT}/examples/ek_ra8d2/hw_pending/usb_role_flip/src
    )
  endif()

  add_executable(${name} ${src_file} $<TARGET_OBJECTS:ra8_core_hal>)
  target_compile_options(${name} PRIVATE -Wall -Wextra -Werror)
  target_compile_definitions(${name} PRIVATE RA8_TEST_REPO_ROOT="${FW_ROOT}")
  set_target_properties(${name} PROPERTIES LINKER_LANGUAGE CXX)
  if(name STREQUAL "test_ra8_nsc_periph_init_cov")
    target_link_options(
      ${name}
      PRIVATE
      -Wl,--wrap=ra8_pwr_init
      -Wl,--wrap=ra8_isr_init
      -Wl,--wrap=ra8_dma_init
    )
  endif()

  target_include_directories(
    ${name}
    PRIVATE ${_ra8_test_include_dirs}
            ${FW_ROOT}/libs/ra8_core/inc
            ${FW_ROOT}/apps/shared_libs/xml/inc
            ${FW_ROOT}/soc/ra8/inc ${FW_ROOT}/libs/ra8_hal/inc
            ${FW_ROOT}/libs/ra8_jpeg/inc
            ${FW_ROOT}/libs/ra8_net_pal/inc
            ${FW_ROOT}/libs/ra8_modem_at/inc
            ${FW_ROOT}/libs/ra8_usb_pal/inc
            ${FW_ROOT}/libs/ra8_fs/inc
            ${FW_ROOT}/libs/ra8_io/inc
            ${FW_ROOT}/apps/shared_libs/compress/inc
            ${FW_ROOT}/libs/ra8_audio/inc
            ${FW_ROOT}/libs/ra8_camera/inc
            ${FW_ROOT}/libs/ra8_camera_io/inc
            ${FW_ROOT}/libs/ra8_ftl/inc
            ${FW_ROOT}/libs/ra8_mem/inc
            ${FW_ROOT}/libs/ra8_num/inc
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
            ${FW_ROOT}/libs/ra8_translate/inc
            ${FW_ROOT}/libs/ra8_app/inc
            ${FW_ROOT}/libs/ra8_tls/inc
            ${FW_ROOT}/libs/ra8_nsc/inc
            ${FW_ROOT}/libs/ra8_ota/inc
            ${FW_ROOT}/libs/ra8_dfu/inc
            ${FW_ROOT}/libs/ra8_devcfg/inc
            ${FW_ROOT}/libs/ra8_wifi/inc
            ${FW_ROOT}/libs/ra8_display_pal/inc
            ${FW_ROOT}/libs/ra8_power_profile/inc
            ${FW_ROOT}/apps/shared_libs/epub/inc
            ${FW_ROOT}/apps/shared_libs/comic/inc
            ${FW_ROOT}/apps/shared_libs/unarch/inc
            ${FW_ROOT}/apps/shared_libs/jof/inc
            ${FW_ROOT}/apps/shared_libs/longstrip/inc
            ${FW_ROOT}/apps/shared_libs/zoom/inc
            ${FW_ROOT}/apps/shared_libs/reflow/inc
            ${FW_ROOT}/apps/shared_libs/webp/inc
            # ra8_webp_arena.h:56 includes "ra8_imgdec_scratch.h", which lives
            # in ra8_imgdec. Handing a test webp/inc without imgdec/inc hands
            # it a header that does not compile.
            ${FW_ROOT}/libs/ra8_imgdec/inc
            # The URL guard under libs/ra8_net_policy/inc and the XML writer
            # under libs/ra8_xml/inc. ra8_core_hal carries both on its PUBLIC
            # set; the tests built from this list hand-roll their own includes.
            ${FW_ROOT}/libs/ra8_net_policy/inc
            ${FW_ROOT}/libs/ra8_xml/inc
            # ra8_path.h is the filesystem path contract under libs/if/inc.
            # Seven target blocks below add this dir by hand; the tests built
            # straight off this shared list, test_ra8_path among them, had no
            # way to reach it.
            ${FW_ROOT}/libs/if/inc
            ${FW_ROOT}/libs/ra8_touch_cal/inc
            ${FW_ROOT}/libs/ra8_epd_cal/inc
            ${FW_ROOT}/libs/ra8_mpu/inc
            ${FW_ROOT}/libs/ra8_psa_crypto/inc
            ${FW_ROOT}/libs/ra8_wdt_supervisor/inc
            ${FW_ROOT}/libs/ra8_board_ek_ra8d2/inc
            ${FW_ROOT}/libs/ra8_lsm6dso/inc
            ${FW_ROOT}/libs/ra8_ov5640/inc
            ${FW_ROOT}/libs/ra8_tz_secure_boot/inc
            ${FW_ROOT}/port/threadx/inc
            ${FW_ROOT}/port/esp-hosted/inc
            ${FW_ROOT}/port/esp-hosted/inc/idf_compat
            ${FW_ROOT}/port/esp-hosted/src
            ${FW_ROOT}/port/esp-hosted/tests/inc
            ${RA8_ESP_HOSTED_HOST_DIR}/host
            ${RA8_ESP_HOSTED_HOST_DIR}/host/api/include
            ${RA8_ESP_HOSTED_HOST_DIR}/host/drivers/transport
            ${RA8_ESP_HOSTED_HOST_DIR}/host/drivers/transport/spi
            ${RA8_ESP_HOSTED_HOST_DIR}/common
            ${RA8_ESP_HOSTED_HOST_DIR}/common/log
            ${RA8_ESP_HOSTED_HOST_DIR}/common/mempool/include
            ${RA8_ESP_HOSTED_HOST_DIR}/common/transport
            ${FW_ROOT}/apps/shared_libs/third_party/miniz
            ${FW_ROOT}/apps/shared_libs/third_party/stb
            ${FW_ROOT}/apps/shared_libs/third_party/xz_embedded
            ${FW_ROOT}/libs/ra8_secure_app/inc
            # Per-module src/ for MC/DC test access (see CLAUDE.md).
            ${FW_ROOT}/libs/ra8_core/src
            ${FW_ROOT}/libs/ra8_hal/src
            ${FW_ROOT}/libs/ra8_secure_app/src
            ${FW_ROOT}/libs/ra8_jpeg/src
            ${FW_ROOT}/libs/ra8_net_pal/src
            ${FW_ROOT}/libs/ra8_modem_at/src
            ${FW_ROOT}/libs/ra8_usb_pal/src
            ${FW_ROOT}/libs/ra8_fs/src
            ${FW_ROOT}/libs/ra8_io/src
            ${FW_ROOT}/libs/ra8_audio/src
            ${FW_ROOT}/libs/ra8_camera/src
            ${FW_ROOT}/libs/ra8_ftl/src
            ${FW_ROOT}/libs/ra8_sdmmc_spi/src
            ${FW_ROOT}/libs/ra8_nsc/src
            ${FW_ROOT}/libs/ra8_ota/src
            ${FW_ROOT}/libs/ra8_dfu/src
            ${FW_ROOT}/libs/ra8_devcfg/src
            ${FW_ROOT}/libs/ra8_wifi/src
            ${FW_ROOT}/libs/ra8_display_pal/src
            ${FW_ROOT}/libs/ra8_power_profile/src
            ${FW_ROOT}/libs/ra8_touch_cal/src
            ${FW_ROOT}/libs/ra8_epd_cal/src
            ${FW_ROOT}/libs/ra8_mpu/src
            ${FW_ROOT}/libs/ra8_psa_crypto/src
            ${FW_ROOT}/libs/ra8_wdt_supervisor/src
            ${FW_ROOT}/libs/ra8_board_ek_ra8d2/src
            ${FW_ROOT}/apps/shared_libs/epub/src
            ${FW_ROOT}/apps/shared_libs/comic/src
            ${FW_ROOT}/apps/shared_libs/unarch/src
            ${FW_ROOT}/apps/shared_libs/jof/src
            ${FW_ROOT}/apps/shared_libs/longstrip/src
            ${FW_ROOT}/apps/shared_libs/zoom/src
            ${FW_ROOT}/apps/shared_libs/reflow/src
     )
  if(REFLOW_USE_LITEHTML)
    # ra8_core_hal is an OBJECT library, so link deps don't propagate
    # automatically; bind litehtml/gumbo directly into each test exe
    # so the v2 adapter's symbols resolve.
    target_link_libraries(${name} PRIVATE litehtml gumbo)
  endif()
  if(name STREQUAL "test_ra8_devcfg")
    target_link_libraries(${name} PRIVATE ra8_zig::ra8_devcfg)
  endif()
  add_test(NAME ${name} COMMAND ${name})
endfunction()

# The public C ABI consumer is registered explicitly for the Zig ABI policy
# inventory. The later auto-glob sees the same source but skips its existing
# target, so this remains one CTest case.
ra8_add_test(test_ra8_net_pal ${CMAKE_CURRENT_SOURCE_DIR}/net/src/test_ra8_net_pal.c)

# Keep the LSM6DSO C ABI consumer registration literal for ABI-policy checks;
# the later auto-glob skips this already-declared target.
ra8_add_test(test_ra8_lsm6dso ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_ra8_lsm6dso.c)

# Auto-discover every test_*.c file in each category's src/ directory and register it
# via ra8_add_test(). The keyboard ABI consumer is security/src/test_ra8_keyboard.c.
# Dropping a new test_foo.c file is enough -- no
# manual list edit required. (CONFIGURE_DEPENDS means CMake re-globs
# on the next build if the directory contents changed.)
# ABI contract test registration: test_ra8_ota_parse_cov.c is included by this glob.
file(GLOB RA8_TEST_SOURCES CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/*/src/test_*.c)

# v1's test_reflow.c and its split sibling test_reflow_api_mcdc.c
# assert on glyph-array internals that v2 deliberately does not populate
# (shared fixture: apps/shared_libs/reflow/tests/inc/reflow_v1_test_util.h); drop them under
# v2 and add the C++ v2 test below in their place.
if(REFLOW_USE_LITEHTML)
  list(REMOVE_ITEM RA8_TEST_SOURCES ${FW_ROOT}/apps/shared_libs/reflow/tests/src/test_reflow.c)
  list(REMOVE_ITEM RA8_TEST_SOURCES
       ${FW_ROOT}/apps/shared_libs/reflow/tests/src/test_reflow_api_mcdc.c
  )
endif()

# test_coverage_compile_all.c is the coverage aggregator: a single
# no-op TU whose only purpose is to force every first-party source
# to be linked with the active coverage instrumentation flags so
# llvm-cov / gcovr can compute uniform repository-wide coverage.
# It contributes zero functional test value, so we exclude it from
# the fast `just quality::local::test` flow (RA8_MCDC=OFF) and only build it when
# `RA8_MCDC=ON`.
if(NOT RA8_MCDC)
  list(REMOVE_ITEM RA8_TEST_SOURCES
       ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_coverage_compile_all.c
  )
endif()

# test_psa_real_kat.c links the REAL crypto backend (TF-PSA-Crypto), not the
# off-target ra8_core_hal, so it is registered by hand below rather than through the
# ra8_add_test() auto-glob (which would splice in the RA8_OFF_TARGET build).
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_psa_real_kat.c)

# test_ra8_cache_store.c needs the vendored LevelX NOR sources + a RAM NOR
# fake + LX_STANDALONE_ENABLE, so it is registered by hand below rather
# than through the ra8_add_test() auto-glob.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_ra8_cache_store.c)

# test_lx_fs_backend.c compiles the vendored LevelX NOR sources + the
# RAM NOR fake + the port/levelx ra8_fs backend shim with LX_STANDALONE_ENABLE,
# so it is registered by hand (tests/cmake/tests_storage.cmake) rather than
# through the ra8_add_test() auto-glob.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_lx_fs_backend.c)

# test_lx_fs_vfs_e2e.c compiles the vendored LevelX NOR sources + the RAM NOR
# fake + the port/levelx backend shim with LX_STANDALONE_ENABLE, so it is
# registered by hand (tests/cmake/tests_storage.cmake) rather than through the
# ra8_add_test() auto-glob.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_lx_fs_vfs_e2e.c)

# test_vfs_port_demo_consumer.c is registered by hand (tests/cmake/tests_storage.cmake): it
# runs the vfs_port_demo binding legs (RAM blockdev -> FAT12 -> VFS -> adapter) as a host
# consumer test, and needs the demo's own workspace ceilings, not the auto-glob's defaults.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_vfs_port_demo_consumer.c)

# test_ra8_freestanding.c tests the project-owned freestanding runtime primitives
# (ra8_freestanding_mem.c, ra8_freestanding_str.c, ra8_freestanding_math.c) with
# RA8_TEST_FREESTANDING so calls demonstrably execute project implementations
# rather than host libc. Registered by hand below with direct sources.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/core/src/test_ra8_freestanding.c)

# test_ra8_rand_stub.c tests the freestanding rand()/srand() override, now Zig,
# and it reaches the unit under test through bare rand()/srand() calls.
# Those only bound to project code while the host glob compiled ra8_rand_stub.c
# into ra8_core_hal, where the strong definitions beat libc. With the C gone the
# same calls would resolve to glibc's rand(), which passes every assertion in
# the file while testing nothing of ours, so the suite follows
# test_ra8_freestanding instead: registered by hand below against the ra8_
# prefixed archive, with RA8_TEST_FREESTANDING rewriting its call sites.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/core/src/test_ra8_rand_stub.c)

# test_cache_store_demo.c compiles the ra8_cache_store_demo example
# core + RAM NOR driver from examples/ plus the vendored LevelX NOR sources with
# LX_STANDALONE_ENABLE, so it is registered by hand below rather than through the
# ra8_add_test() auto-glob.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_cache_store_demo.c)

# test_mbedtls_psa_rng.c compiles the HTTPS example's production RNG adapter
# with RA8_OFF_TARGET undefined and a test-scoped PSA ABI header. Register it by
# hand in tests_crypto.cmake so the shared off-target object library cannot hide
# the production callback body.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/security/src/test_mbedtls_psa_rng.c)

# test_ra8_npu.c drives the Arm Ethos-U55 NPU driver, whose body in
# ra8_npu.c is device-gated behind RA8_HAS_NPU (RA8P1-only). The shared ra8_core_hal
# object library is compiled for the default RA8D2, so its ra8_npu.c is an EMPTY
# TU with no NPU symbols. It is registered by hand below with -DRA8_DEVICE_RA8P1
# (which makes ra8_device.h define RA8_HAS_NPU) so a live ra8_npu.c is compiled and
# linked; the auto-glob would build it for the RA8D2 and fail to resolve the NPU
# API. This is the same "compile one TU under a different device profile" pattern
# as the old test_ra8_rsip_devsec_failclosed target (removed with RA8FW-1064).
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_ra8_npu.c)

# test_ra8_npu_loader.c drives the .npub Vela-blob loader
# (ra8_npu_loader.c), which -- like ra8_npu.c -- is device-gated behind
# RA8_HAS_NPU (RA8P1-only) and turns a committed golden model container
# (tools/vela/generated/ra8_npu_model_addk_fake.h) into an ra8_npu_job_t. It is
# registered by hand below with -DRA8_DEVICE_RA8P1 (same pattern as test_ra8_npu)
# so the live loader + driver bodies compile and link; the auto-glob would build
# it for the RA8D2 and fail to resolve the ra8_npu_* API.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/misc/src/test_ra8_npu_loader.c)

# test_ra8_c6link.c / test_ra8_c6link_wire.c drive libs/ra8_c6link, which
# speaks the vendored esp-hosted protobuf wire format. They therefore need the
# generated codec + the protobuf-c runtime compiled alongside them and the
# esp-hosted include path, neither of which ra8_core_hal carries, so both are
# registered by hand in tests_c6link.cmake rather than through the auto-glob.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_c6link.c)
list(REMOVE_ITEM RA8_TEST_SOURCES
     ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_c6link_session.c
)
list(REMOVE_ITEM RA8_TEST_SOURCES
     ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_c6link_transport.c
)
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_c6link_wire.c)
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_ble_c6link.c)
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_app_c6_ble_hci.c)
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_app_c6_ble_nimble.c)
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/nimble_npl_host.c)

# test_ra8_wifi_c6link.c drives the ESP32-C6 ra8_wifi backend, which -- like the
# c6link tests above -- links libs/ra8_c6link + the vendored codec against the
# co-processor model, none of which ra8_core_hal carries. It is registered by
# hand in tests_wifi.cmake. (The pure facade test, test_ra8_wifi.c, stays in the
# auto-glob: it needs only ra8_core_hal and its own mock backend.)
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_wifi_c6link.c)

# test_app_wifi_hal_join.c drives the wifi_hal_join example's core on the host.
# It compiles the example's src/wifi_hal_core.c and adds the example include
# dir, so it is registered by hand in tests_wifi.cmake rather than the auto-glob.
list(REMOVE_ITEM RA8_TEST_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/mocks/src/test_app_wifi_hal_join.c)

# Fixture tests speak custom C ABI boundaries with Zig/Rust libraries and are
# registered explicitly in tests_zig_abi.cmake and rust_abi_contract.cmake.
list(REMOVE_ITEM RA8_TEST_SOURCES
     ${CMAKE_CURRENT_SOURCE_DIR}/abi_chain_fixture/src/test_c_consumer.c
)
list(REMOVE_ITEM RA8_TEST_SOURCES
     ${CMAKE_CURRENT_SOURCE_DIR}/rust_abi_fixture/src/test_c_consumer.c
)
list(REMOVE_ITEM RA8_TEST_SOURCES
     ${CMAKE_CURRENT_SOURCE_DIR}/zig_abi_fixture/src/test_abi_fixture.c
)

foreach(src ${RA8_TEST_SOURCES})
  get_filename_component(name ${src} NAME_WE)
  if(NOT TARGET ${name})
    ra8_add_test(${name} ${src})
  endif()
endforeach()

# Application libraries keep their host tests beside the production sources.
# Discover them before the target-specific wiring below so every if(TARGET ...)
# block configures the target it describes.  Derive the scope from the product
# tiers rather than listing library names: a new or moved library must enter
# CTest without a second registration edit.
file(
  GLOB
  APP_TEST_SOURCES
  CONFIGURE_DEPENDS
  ${FW_ROOT}/apps/board/stand_alone/*/tests/src/test_*.c
  ${FW_ROOT}/apps/shared_libs/*/tests/src/test_*.c
)

foreach(src ${APP_TEST_SOURCES})
  get_filename_component(name ${src} NAME_WE)
  if(NOT TARGET ${name})
    ra8_add_test(${name} ${src})
  endif()
endforeach()

# RA8P1 deliberately exports the same substitutable BSP names as EK-RA8D2, so
# one focused test links it under private symbol spellings and the default
# EK-RA8D2 host object library can stay linked without duplicate definitions
# while the RA8P1 console path still contributes real coverage.
#
# The implementation is Zig now, so the renaming moved from a wall of
# per-symbol -D defines to the archive's own -Dabi-prefix=ra8p1_test_ build,
# registered as ra8_zig::ra8_board_ra8p1_prefixed in zig_libraries.cmake. Same
# mechanism ra8_zig::ra8_core_freestanding_prefixed already uses, and the same
# test_* spellings the defines produced, so the suite's calls are unchanged.
target_link_libraries(test_ra8_board_ra8p1_cov PRIVATE ra8_zig::ra8_board_ra8p1_prefixed)
target_include_directories(test_ra8_board_ra8p1_cov PRIVATE ${FW_ROOT}/libs/ra8_board_ra8p1/inc)
target_link_options(
  test_ra8_board_ra8p1_cov
  PRIVATE
  -Wl,--wrap=ra8_cgc_get_clock_hz
  -Wl,--wrap=ra8_gpio_output_init
  -Wl,--wrap=ra8_gpio_input_init
  -Wl,--wrap=ra8_gpio_write
  -Wl,--wrap=ra8_gpio_toggle
  -Wl,--wrap=ra8_gpio_read
  -Wl,--wrap=ra8_icu_configure_irq_pin
  -Wl,--wrap=ra8_isr_register
  -Wl,--wrap=ra8_pfs_route_peripheral
  -Wl,--wrap=ra8_sci_init
  -Wl,--wrap=ra8_sci_write_polling
  -Wl,--wrap=ra8_sci_getc_polling
  -Wl,--wrap=ra8_sci_flush
)

# The reusable EK-RA8D2 network-provision parser lives beside the examples
# rather than under apps/shared_libs, so it is outside APP_TEST_SOURCES. Build
# the production translation unit into its focused host test explicitly; the
# standard ra8_add_test profile supplies ra8_core_hal and the host warnings.
ra8_add_test(
  test_ra8_net_provision
  ${FW_ROOT}/examples/ek_ra8d2/common/network_provision/tests/src/test_ra8_net_provision.c
)
target_sources(
  test_ra8_net_provision
  PRIVATE ${FW_ROOT}/examples/ek_ra8d2/common/network_provision/src/ra8_net_provision.c
)
target_include_directories(
  test_ra8_net_provision PRIVATE ${FW_ROOT}/examples/ek_ra8d2/common/network_provision/inc
  ${FW_ROOT}/libs/ra8_imgdec/inc
)

# Reuse the hosted Alphabet Soup project's complete production-source closure
# and focused test target. Because this subdirectory inherits the root host
# coverage options, both the solver and its CLI wrapper contribute execution
# data to the one tree-wide trace instead of remaining a separate local build.
if(NOT TARGET test_alphabet_soup)
  add_subdirectory(${FW_ROOT}/apps/host/alphabet_soup ${CMAKE_BINARY_DIR}/_alphabet_soup)
endif()

# The strict book-stream MC/DC vectors call documented private validator seams
# whose types and declarations remain outside the public library ABI. The
# strict-reader suites and the per-operand MC/DC suites are two translation
# units so neither reaches the file-size cap, and each links its own copy of
# the shared RABOOK1 fixture so neither test process depends on state owned by
# its sibling.
foreach(book_stream_test IN ITEMS test_book_stream test_book_stream_mcdc)
  if(TARGET ${book_stream_test})
    target_include_directories(${book_stream_test} PRIVATE ${FW_ROOT}/apps/shared_libs/book/src)
    target_sources(
      ${book_stream_test} PRIVATE ${FW_ROOT}/apps/shared_libs/book/tests/src/book_stream_fixture.c
    )
  endif()
endforeach()

# The DOCTYPE lexer's entry guard re-checks a nine-byte prefix that
# xml_reader_next() has already matched, so its length and mismatch
# operands are only reachable through priv_xml_doctype(), declared in the
# module's xml_internal.h (see CLAUDE.md "Test access to internal
# symbols"). Expose that src/ directory to the XML reader test alone.
if(TARGET test_xml)
  target_include_directories(test_xml PRIVATE ${FW_ROOT}/apps/shared_libs/xml/src)
endif()

# The resident and streaming RABOOK1 tests share one caller-owned fixture
# implementation. Compile it into each standalone executable so neither test
# depends on state or symbols owned by its sibling process.
foreach(rabook_compile_test IN ITEMS test_rabook_compile test_rabook_compile_stream)
  if(TARGET ${rabook_compile_test})
    target_sources(
      ${rabook_compile_test}
      PRIVATE ${FW_ROOT}/apps/shared_libs/rabook_compile/tests/src/rabook_compile_test_fixture.c
    )
  endif()
endforeach()

# The portable-filesystem conformance test runs the same vectors against the
# firmware VFS adapter (from ra8_core_hal) and this hosted POSIX port. Keep the
# POSIX source out of the firmware object library by adding it only here.
if(TARGET test_fw_if_fs)
  target_sources(
    test_fw_if_fs
    PRIVATE ${FW_ROOT}/tests/misc/src/fw_if_fs_posix_cases_test.c
            ${FW_ROOT}/tests/misc/src/fw_if_fs_posix_root_test.c
            ${FW_ROOT}/tests/support/src/fw_if_fs_contract_test.c
            ${FW_ROOT}/tests/support/src/fw_if_fs_cursor_test.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_bind.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_common.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_stream.c
  )
  target_include_directories(
    test_fw_if_fs
    PRIVATE ${FW_ROOT}/libs/if/inc
            ${FW_ROOT}/libs/if_ra8_vfs/inc
            ${FW_ROOT}/port/posix/inc
            ${FW_ROOT}/port/posix/src
  )
endif()

# The raw POSIX directory test compiles the hosted adapter with a private read
# injection seam. Production builds do not define RA8_POSIX_TEST and therefore
# contain neither the mutable seam nor its setter.
if(TARGET test_fw_if_fs_posix_raw)
  target_sources(
    test_fw_if_fs_posix_raw
    PRIVATE ${FW_ROOT}/port/posix/src/fw_if_fs_posix.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_bind.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_common.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_stream.c
  )
  target_include_directories(
    test_fw_if_fs_posix_raw PRIVATE ${FW_ROOT}/libs/if/inc ${FW_ROOT}/port/posix/inc
                                    ${FW_ROOT}/port/posix/src
  )
  target_compile_definitions(test_fw_if_fs_posix_raw PRIVATE RA8_POSIX_TEST)
  if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    target_compile_definitions(test_fw_if_fs_posix_raw PRIVATE RA8_POSIX_CLOSE_WRAP_TEST)
    target_link_options(test_fw_if_fs_posix_raw PRIVATE "-Wl,--wrap=close")
  endif()
endif()

# The host composition root binds the POSIX filesystem, the standard stream
# pair and the scratch arena in one call. Its test links the hosted port
# directly for the same reason the conformance tests above do: the POSIX
# sources must stay out of the firmware object library.
if(TARGET test_ra8_host)
  target_sources(
    test_ra8_host
    PRIVATE ${FW_ROOT}/port/posix/src/ra8_host.c
            ${FW_ROOT}/port/posix/src/ra8_io_stream_posix.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_bind.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_common.c
            ${FW_ROOT}/port/posix/src/fw_if_fs_posix_stream.c
  )
  target_include_directories(
    test_ra8_host PRIVATE ${FW_ROOT}/libs/if/inc ${FW_ROOT}/port/posix/inc
                          ${FW_ROOT}/port/posix/src
  )
  target_compile_definitions(test_ra8_host PRIVATE _GNU_SOURCE RA8_OFF_TARGET)
endif()

# The exact decimal -> binary64 conversion promoted out of the downloader's
# state codec. The glob builds the case file alone, so the implementation
# joins it here (RA8FW-302). It is Zig now, so the archive is linked rather than a
# library TU compiled in by path.
if(TARGET test_ra8_num_decimal)
  target_link_libraries(test_ra8_num_decimal PRIVATE ra8_zig::ra8_num)
endif()

# ---------------------------------------------------------------------------
# test_app_ereader_manga: the ereader_manga host twin drives the app's shared
# pan/zoom presentation model directly, so compile the app's src/mg_reader.c into
# the test target (and expose its inc/) -- the tested render IS the production
# render. The JOF / gfx / tile-cache libraries it calls already come from
# the ra8_core_hal object library the auto-glob linked.
# ---------------------------------------------------------------------------
if(TARGET test_app_ereader_manga)
  target_sources(
    test_app_ereader_manga
    PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_reader.c
            ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate.c
  )
  target_include_directories(
    test_app_ereader_manga PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_manga/inc
  )
endif()

if(TARGET test_app_ereader_manga_translate)
  target_sources(
    test_app_ereader_manga_translate
    PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_reader.c
            ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate.c
            ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate_fixture.c
  )
  target_include_directories(
    test_app_ereader_manga_translate
    PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_manga/inc
  )
endif()

if(TARGET test_app_translate_eval_e2e)
  target_sources(
    test_app_translate_eval_e2e
    PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/translate_eval_e2e/src/translate_e2e_core.c
            ${FW_ROOT}/examples/ek_ra8d2/hw_pending/translate_eval_e2e/src/translate_e2e_fixture.c
  )
  target_include_directories(
    test_app_translate_eval_e2e
    PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/translate_eval_e2e/inc
  )
endif()

if(TARGET test_ereader_pageturn)
  target_include_directories(
    test_ereader_pageturn PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_validated/hil/ereader_ui/inc
  )
endif()

if(TARGET test_ereader_panel)
  target_sources(
    test_ereader_panel PRIVATE ${FW_ROOT}/apps/board/stand_alone/ereader/src/er_panel.c
  )
  target_include_directories(
    test_ereader_panel PRIVATE ${FW_ROOT}/apps/board/stand_alone/ereader/inc
  )
endif()

if(TARGET test_ereader_lowpower)
  target_sources(
    test_ereader_lowpower PRIVATE ${FW_ROOT}/apps/board/stand_alone/ereader/src/er_lowpower.c
  )
  target_include_directories(
    test_ereader_lowpower PRIVATE ${FW_ROOT}/apps/board/stand_alone/ereader/inc
  )
endif()

foreach(shelf_test IN ITEMS test_ra8_shelf_classify test_app_ereader_shelf_comic)
  if(TARGET ${shelf_test})
    target_include_directories(
      ${shelf_test} PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hil_needs_revalidation/ereader_shelf/inc
    )
  endif()
endforeach()

# ---------------------------------------------------------------------------
# test_app_ereader_zoom: the ereader_zoom host twin drives the app's own
# ez_scene.c, so the four framebuffer hashes it asserts come out of the
# PRODUCTION render rather than a re-implementation -- which is the only thing
# that makes them a golden for hil.conf's banner. zoom / ra8_gfx /
# ra8_mem already come from the ra8_core_hal object library the auto-glob linked.
# ---------------------------------------------------------------------------
if(TARGET test_app_ereader_zoom)
  if(TARGET ra8_c6link_app_soup)
    # The twin links the c6link archive (directory scope below), whose ABI
    # objects call the vendored protobuf soup. The c6link test executables
    # compile that soup explicitly (tests_c6link.cmake); the twin carries no
    # copy of its own, so it gets the shared object library here. Target
    # builds take the soup from cmake/esp_hosted.cmake's esp_hosted_objs.
    target_sources(
      test_app_ereader_zoom
      PRIVATE $<TARGET_OBJECTS:ra8_c6link_app_soup>
    )
  endif()
  target_sources(
    test_app_ereader_zoom
    PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_zoom/src/ez_scene.c
  )
  target_include_directories(
    test_app_ereader_zoom PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/ereader_zoom/inc
  )
endif()

# ---------------------------------------------------------------------------
# test_zoom: the zoom suite links the c6link archive the same way the twin
# does (directory scope below), so its ABI objects call the vendored protobuf
# soup and need the shared object library for rpc__init and the message
# __init symbols, exactly as the twin above gets them. Target builds take
# the soup from cmake/esp_hosted.cmake's esp_hosted_objs.
# ---------------------------------------------------------------------------
if(TARGET test_zoom)
  if(TARGET ra8_c6link_app_soup)
    target_sources(
      test_zoom
      PRIVATE $<TARGET_OBJECTS:ra8_c6link_app_soup>
    )
  endif()
endif()

# ---------------------------------------------------------------------------
# test_app_threadx_levelx_demo: links the c6link archive the same way the twin
# and test_zoom do (directory scope below), so its ABI objects call the
# vendored protobuf soup and need the shared object library for rpc__init and
# the message __init symbols, exactly as the two targets above get them.
# ---------------------------------------------------------------------------
if(TARGET test_app_threadx_levelx_demo)
  if(TARGET ra8_c6link_app_soup)
    target_sources(
      test_app_threadx_levelx_demo
      PRIVATE $<TARGET_OBJECTS:ra8_c6link_app_soup>
    )
  endif()
endif()

# ---------------------------------------------------------------------------
# test_app_blink_m33_hal: the blink_m33_hal host twin drives the example's own
# blink_m33_hal.h step (the exact function the CPU1 firmware loop calls), so the
# LED1 PCNTR1 effect it asserts comes out of the PRODUCTION step rather than a
# re-implementation. ra8_pcntr.h / the PORT layer already come from the
# ra8_core_hal object library the auto-glob linked; only the app's include dir
# is added so blink_m33_hal.h resolves.
# ---------------------------------------------------------------------------
if(TARGET test_app_blink_m33_hal)
  target_include_directories(
    test_app_blink_m33_hal PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_pending/blink_m33_hal/inc
  )
endif()

# The hosted stream adapter is compiled only into its focused target: firmware
# compositions never acquire POSIX descriptor dependencies transitively.
if(TARGET test_ra8_io_stream_posix)
  target_sources(test_ra8_io_stream_posix PRIVATE ${FW_ROOT}/port/posix/src/ra8_io_stream_posix.c)
  target_include_directories(
    test_ra8_io_stream_posix PRIVATE ${FW_ROOT}/port/posix/inc ${FW_ROOT}/port/posix/src
  )
endif()

# The strict book-stream MC/DC vectors call documented private validator seams
# whose types and declarations remain outside the public library ABI. The
# strict-reader suites and the per-operand MC/DC suites are two translation
# units so neither reaches the file-size cap, and each links its own copy of
# the shared RABOOK1 fixture so neither test process depends on state owned by
# its sibling.
foreach(book_stream_test IN ITEMS test_book_stream test_book_stream_mcdc)
  if(TARGET ${book_stream_test})
    target_include_directories(${book_stream_test} PRIVATE ${FW_ROOT}/apps/shared_libs/book/src)
    target_sources(
      ${book_stream_test} PRIVATE ${FW_ROOT}/apps/shared_libs/book/tests/src/book_stream_fixture.c
    )
  endif()
endforeach()

# The resident and streaming RABOOK1 tests share one caller-owned fixture
# implementation. Compile it into each standalone executable so neither test
# depends on state or symbols owned by its sibling process.
foreach(rabook_compile_test IN ITEMS test_rabook_compile test_rabook_compile_stream)
  if(TARGET ${rabook_compile_test})
    target_sources(
      ${rabook_compile_test}
      PRIVATE ${FW_ROOT}/apps/shared_libs/rabook_compile/tests/src/rabook_compile_test_fixture.c
    )
  endif()
endforeach()

# test_ra8_freestanding: standalone executable linking the project-owned
# freestanding runtime primitives, proving execution of project primitives
# without host libc substitution. The implementations are Zig now, so
# the three .c files this used to compile are gone and the suite links the
# ra8_ prefixed copy of ra8_core's archive instead (see
# ra8_zig::ra8_core_freestanding_prefixed in zig_libraries.cmake). The suite
# still defines RA8_TEST_FREESTANDING itself, which is what turns its bare
# memset / strlen / abs calls into the ra8_ names that archive exports; a bare
# memset from the archive would collide with this host's real libc.
# -fno-builtin keeps the host compiler from folding direct primitive calls
# into builtins, which would bypass the implementations under test.
add_executable(
  test_ra8_freestanding ${CMAKE_CURRENT_SOURCE_DIR}/core/src/test_ra8_freestanding.c
)
target_link_libraries(test_ra8_freestanding PRIVATE ra8_zig::ra8_core_freestanding_prefixed)
target_compile_definitions(test_ra8_freestanding PRIVATE RA8_TEST_FREESTANDING)
target_compile_options(test_ra8_freestanding PRIVATE -Wall -Wextra -Werror -fno-builtin)
target_include_directories(
  test_ra8_freestanding PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS} ${FW_ROOT}/libs/ra8_core/inc
)
add_test(NAME test_ra8_freestanding COMMAND test_ra8_freestanding)

# test_ra8_rand_stub: the same standalone shape for the same reason.
# rand() and srand() are libc-named primitives, so they live in the
# freestanding archive beside memset and abs rather than in ra8_core_zig, and a
# host binary that link_libraries()'d the bare-name archive would collide with
# its own libc. RA8_TEST_FREESTANDING turns this suite's rand()/srand() into
# ra8_rand()/ra8_srand(), which is what the prefixed archive exports.
# -fno-builtin matches the sibling suite: nothing here should be folded away
# before it reaches the implementation under test.
add_executable(test_ra8_rand_stub ${CMAKE_CURRENT_SOURCE_DIR}/core/src/test_ra8_rand_stub.c)
target_link_libraries(test_ra8_rand_stub PRIVATE ra8_zig::ra8_core_freestanding_prefixed)
target_compile_definitions(test_ra8_rand_stub PRIVATE RA8_TEST_FREESTANDING)
target_compile_options(test_ra8_rand_stub PRIVATE -Wall -Wextra -Werror -fno-builtin)
target_include_directories(
  test_ra8_rand_stub PRIVATE ${RA8_TEST_SHARED_INCLUDE_DIRS} ${FW_ROOT}/libs/ra8_core/inc
)
add_test(NAME test_ra8_rand_stub COMMAND test_ra8_rand_stub)
