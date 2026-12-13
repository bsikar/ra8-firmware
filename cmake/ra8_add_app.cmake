# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# cmake/ra8_add_app.cmake -- shared per-app firmware build recipe.
#
# Each example app's CMakeLists.txt is reduced to a thin stub:
#
#     cmake_minimum_required(VERSION 3.20)
#     get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
#     if(NOT _ra8_has_parent)
#       project(blink LANGUAGES C ASM)
#     endif()
#     include(ra8_add_app)
#     ra8_add_app(NAME blink STACK_BYTES 2200 DESCRIPTION "Bare-metal blink firmware")
#
# The bare include(ra8_add_app) works from any depth because
# cmake/ra8_bootstrap.cmake -- included by the toolchain file and by the repo
# root -- puts <repo>/cmake on CMAKE_MODULE_PATH. Apps still carrying the
# old open-coded walk up the directory tree keep working unchanged; both forms
# resolve to this file.
#
# ra8_add_app() builds <NAME>.elf/.hex/.bin from:
#   - src/main.c                     : always taken from the app dir
#   - src/vector_table.c / src/system_init.c / src/secure_exception.c /
#     src/nmi_exception.c / src/trustzone_init.c :
#       resolved in four rungs -- the app's own src/<file>.c, then the board's
#       src/boot/<BOOT_PROFILE>/<file>.{c,zig}, then a board-level override
#       under libs/ra8_board_<BOARD>/src/boot/, and finally the shared RA8 SoC
#       default under soc/ra8/boot/ (BOARD defaults to ek_ra8d2). Apps with a
#       divergent startup keep their own copy and override it.
#   - linker_script.ld               : the app's local copy if it exists
#       (divergent maps: dual-core, TrustZone, bootloader banks), else the
#       selected board's canonical single-core map
#       libs/ra8_board_<BOARD>/ld/linker_script.ld, optionally composed with a
#       generated fragment (see THREADX_HEAP below)
#   - the ra8_* libraries (ra8_secure_app carries the Ring 5 secure substrate)
#
# Options:
#   NAME <n>            (required) app + elf base name
#   STACK_BYTES <n>     per-function stack-frame budget (default 2200)
#   DESCRIPTION <s>     project() description for standalone builds
#   THREADX_HEAP <r>    compose the board linker script with a generated
#                       fragment that PROVIDEs g_ra8_threadx_unused_memory_start
#                       at ORIGIN(<r>), e.g. THREADX_HEAP SDRAM. Lets a ThreadX
#                       app add that one symbol without forking the whole board
#                       memory map. Rejected if the app also ships its
#                       own linker_script.ld, which already has full control.
#   CPU1_IMAGE          compose the board linker script with a generated
#                       fragment that places .cpu1_image at the board's CPU1
#                       window and defines g_ra8_ls_cpu1_mram_start /
#                       g_ra8_ls_cpu1_stack_top. Pass it on any app that also
#                       calls ra8_add_cpu1_image(). Before this option the only
#                       way to get those was a per-app linker_script.ld, so nine
#                       dual-core apps each forked the whole 340-line board map
#                       to gain one section and two symbols (RA8FW-309). Rejected if
#                       the app also ships its own linker_script.ld.
#   NS_INLINE_IMAGE     compose the board linker script with a generated
#                       fragment that places the .ns_vectors / .ns_text /
#                       .ns_rodata / .ns_bss sections of a SINGLE-IMAGE
#                       TrustZone app, and defines g_ra8_ls_ns_bss_start /
#                       g_ra8_ls_ns_bss_end / g_ra8_ls_ns_stack_top. For an app
#                       whose NS world rides inside the Secure ELF in sections
#                       the SAU later reclassifies -- NOT for one that links a
#                       separate NS ELF, which is ra8_add_ns_image()'s job and
#                       uses a different window (RA8FW-309). Rejected if the app
#                       also ships its own linker_script.ld.
#   BOARD <b>           board-support layer under libs/ra8_board_<b> (default
#                       ek_ra8d2). Selects which board layer supplies the fallback
#                       boot files, the board src glob, the fallback linker script,
#                       and the board include path. Left unset every existing app
#                       resolves to libs/ra8_board_ek_ra8d2 -- the exact hardcoded
#                       paths this recipe used before the parameter existed, so the
#                       default build is byte-for-behaviour unchanged. The RA8P1
#                       foundation apps pass BOARD ra8p1 to build against the
#                       libs/ra8_board_ra8p1 layer (issue RA8FW-260).
#   NO_NSC              exclude the ra8_nsc sources (secure-only dual-core apps)
#   USES <m>...         vendored middleware to enable + link. Each <m> maps to
#                       cmake/<m>.cmake (interface lib target <m>) and, when a
#                       global property RA8_<M>_PORT_SOURCES exists, that
#                       property's bridge sources. Recognised: threadx usbx
#                       netxduo levelx nimble mbedtls. In standalone
#                       builds RA8_USE_<M> defaults ON; in the aggregate build it
#                       stays as the top-level set it, and an app whose
#                       middleware is OFF skips itself.
#   LIBS <l>...         extra first-party libraries under libs/<l> to glob +
#                       add to the include path.
#   OFF_TARGET_LIBS <l>...     like LIBS, but the library's sources are compiled with
#                       RA8_OFF_TARGET defined.
#   EXTRA_SRCS <f>...   explicit extra .c files compiled into this app (paths
#                       relative to the app dir or absolute). Each file's parent
#                       directory is added to the include path so a co-located
#                       header is found. Use this to share a helper TU across
#                       sibling apps (e.g. examples/.../common/src/foo.c) without a
#                       full library.
#   AUX_SRCS <f>...     sources under src/ that belong to a separately defined
#                       executable rather than the primary app image. Paths are
#                       relative to the app dir or absolute.
#
# Implemented as a macro so project()/set()/return() land in the caller's
# directory scope (project() may not be called from a function, and the
# middleware skip-guard must return from the app's own CMakeLists).
#
#

# Captured at include time (file scope) so it points at cmake/, not the
# caller's dir -- inside a macro CMAKE_CURRENT_LIST_DIR is the caller's.
set(_RA8_ADD_APP_DIR "${CMAKE_CURRENT_LIST_DIR}")

# The two largest phases of ra8_add_app() live beside this file, one per
# question they answer. Included once here; both define a macro that
# ra8_add_app() calls, so the expanded result is the code that was inline.
include(${_RA8_ADD_APP_DIR}/ra8_app/sources.cmake)
include(${_RA8_ADD_APP_DIR}/ra8_app/vendored.cmake)
include(${_RA8_ADD_APP_DIR}/ra8_app/zig_libs.cmake)
include(${_RA8_ADD_APP_DIR}/ra8_add_ns_image.cmake)

# Declare one cross-compiled example application.
#
# Generates the .elf/.hex/.bin targets, links the shared library set plus
# any LIBS the app names, applies the project warning profile at the app's
# STACK_BYTES budget, and wires the per-app linker script. A macro rather
# than a function so a standalone `cmake -S <app> -B build` can re-run
# project() in the caller's scope.
#
#   NAME        <app>          target basename (required)
#   STACK_BYTES <n>            -Wstack-usage budget (default 2200)
#   DESCRIPTION <text>         project() description
#   BOARD       <lib>          board support library
#   NO_NSC                     skip the TrustZone NSC veneer objects
#   SRAM_TEXT   <file.c>...    run these sources' .text from SRAM, loaded from MRAM
#   MRAM_LENGTH <size>         override the board's MRAM bank size (bootloader banks)
#   USES/LIBS/OFF_TARGET_LIBS  extra link libraries (firmware / ra8_emulator)
#   NSC_SRCS/EXTRA_SRCS        extra sources
#   AUX_SRCS                   src/ files owned by auxiliary image targets
# Suppression rationale: this macro is the app feature matrix; splitting it would scatter it.
# cmake-lint: disable=R0912,R0915
#
# The branch and statement ceilings are waived for this macro alone. Its 51
# branches ARE the app matrix -- one arm per optional feature an app can ask
# for (TrustZone NSC, CPU1 image, board, off-target libs, extra sources). Splitting
# it into helpers would not remove a branch, only move it somewhere the app
# author has to go and find. The waiver is per-file and deliberate; the
# global ceilings in .cmake-format.yaml stay at cmakelang defaults so no
# other listfile inherits it.
macro(ra8_add_app)
  cmake_parse_arguments(
    _RA8_APP
    "NO_NSC;CPU1_IMAGE;NS_INLINE_IMAGE"
    "NAME;STACK_BYTES;DESCRIPTION;BOARD;THREADX_HEAP;MRAM_LENGTH;BOOT_PROFILE"
    "USES;LIBS;OFF_TARGET_LIBS;NSC_SRCS;EXTRA_SRCS;AUX_SRCS;SRAM_TEXT"
    ${ARGN}
  )

  if(NOT _RA8_APP_NAME)
    message(FATAL_ERROR "ra8_add_app(): NAME is required")
  endif()
  if(NOT _RA8_APP_STACK_BYTES)
    set(_RA8_APP_STACK_BYTES 2200)
  endif()
  if(NOT _RA8_APP_DESCRIPTION)
    set(_RA8_APP_DESCRIPTION "RA8D2 firmware: ${_RA8_APP_NAME}")
  endif()
  # Board-support layer selector (issue RA8FW-260). Unset -> ek_ra8d2, so every
  # existing app resolves to the exact libs/ra8_board_ek_ra8d2 paths this recipe
  # hardcoded before the parameter existed and rebuilds byte-identically.
  if(NOT _RA8_APP_BOARD)
    set(_RA8_APP_BOARD "ek_ra8d2")
  endif()

  # Repo root = parent of the dir holding this file (cmake/).
  get_filename_component(RA8_REPO_ROOT "${_RA8_ADD_APP_DIR}/.." ABSOLUTE)

  # Absolute path to the selected board layer. All four board references below
  # (fallback boot files, board src glob, fallback linker script, board include
  # path) derive from this one variable so the board is swapped in one place.
  set(_ra8_board_dir "${RA8_REPO_ROOT}/libs/ra8_board_${_RA8_APP_BOARD}")
  if(NOT EXISTS "${_ra8_board_dir}")
    message(
      FATAL_ERROR "ra8_add_app(): BOARD '${_RA8_APP_BOARD}' has no layer at ${_ra8_board_dir}"
    )
  endif()

  # ---- standalone vs embedded -------------------------------------------
  # NOTE: the per-app stub already contains its own literal, guarded
  # project() call -- CMake requires the top-level listfile of a standalone
  # `cmake -S . -B build` to contain a direct project() command, and a call
  # made here from inside a macro does not satisfy that rule. This second
  # project() re-affirms it with the shared VERSION and the app description;
  # it is cheap (compiler detection is already cached) and warning-free. Do
  # not remove the stub's project() to "dedupe" -- the dev warning returns.
  get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
  if(NOT _ra8_has_parent)
    file(READ "${RA8_REPO_ROOT}/VERSION" _ra8_ver)
    string(STRIP "${_ra8_ver}" _ra8_ver)
    project(
      ${_RA8_APP_NAME}
      LANGUAGES C ASM
      VERSION ${_ra8_ver}
      DESCRIPTION "${_RA8_APP_DESCRIPTION}"
    )
    if(NOT CMAKE_BUILD_TYPE)
      set(CMAKE_BUILD_TYPE
          RelWithDebInfo
          CACHE STRING "Build type" FORCE
      )
    endif()
    set(CMAKE_C_STANDARD 23)
    set(CMAKE_C_STANDARD_REQUIRED ON)
    set(CMAKE_C_EXTENSIONS ON)
    set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
    set(CMAKE_C_FLAGS_DEBUG "-O0 -g3 -DDEBUG")
    set(CMAKE_ASM_FLAGS_DEBUG "-g3")
    set(CMAKE_C_FLAGS_RELEASE "-Os -g1 -DNDEBUG")
    set(CMAKE_ASM_FLAGS_RELEASE "-g1")
    set(CMAKE_C_FLAGS_RELWITHDEBINFO "-Og -g3")
    set(CMAKE_ASM_FLAGS_RELWITHDEBINFO "-g3")
    option(RA8_TRUSTZONE_ENABLE "Enable Cortex-M85 TrustZone (-mcmse + SAU)" OFF)
  endif()

  # ---- vendored middleware (USES) ---------------------------------------
  # For each requested middleware: default RA8_USE_<M> ON in standalone
  # builds, skip the whole app if it is OFF, then pull in cmake/<m>.cmake
  # (which defines the interface library target <m>).
  foreach(_ra8_use ${_RA8_APP_USES})
    string(TOUPPER "${_ra8_use}" _ra8_use_up)
    if(NOT _ra8_has_parent)
      option(RA8_USE_${_ra8_use_up} "Enable the vendored ${_ra8_use}" ON)
    endif()
    if(NOT RA8_USE_${_ra8_use_up})
      message(STATUS "${_RA8_APP_NAME}: skipped (RA8_USE_${_ra8_use_up} is OFF)")
      return()
    endif()
    if(NOT TARGET ${_ra8_use})
      include(${RA8_REPO_ROOT}/cmake/${_ra8_use}.cmake OPTIONAL)
    endif()
  endforeach()

  # ---- insecure placeholder-crypto opt-in ------------------
  # Several secure-side TUs (libs/ra8_secure_app/src/{secure_trng,key_import,
  # key_vault}.c
  # and libs/ra8_hal/src/ra8_rsip_key_injection.c) ship an INSECURE placeholder
  # body (a deterministic PRNG "TRNG", a forgeable key-import MAC, a plain-SRAM
  # key vault, a non-cryptographic RSIP key-wrap) that is only safe under an
  # off-target build or an explicitly-declared dev/eval image. Each such body is
  # wrapped in `#if defined(RA8_INSECURE_STUB_CRYPTO) || defined(RA8_OFF_TARGET)`
  # and its `#else` fails closed (every entry point returns a hard error). This
  # option is OFF by default so a release/HIL firmware image that forgets to
  # swap in a real crypto backend fails closed instead of silently shipping the
  # stub. A dev/eval firmware image opts in with -DRA8_INSECURE_STUB_CRYPTO=ON.
  option(RA8_INSECURE_STUB_CRYPTO "compile insecure placeholder crypto (off-target only)" OFF)

  include(${RA8_REPO_ROOT}/cmake/ra8_warnings.cmake)
  include(${RA8_REPO_ROOT}/cmake/ra8_shared_libs.cmake)

  # The app source list and its LIBS expansion (cmake/ra8_app/sources.cmake).
  _ra8_app_collect_sources()
  # ---- prebuilt universal-library fast path (CI cross-build) ------------
  # When RA8_SHARED_LIB_ARCHIVE points at a prebuilt libra8_shared_<board>.a
  # (scripts/builders/all_examples.sh sets it for the "Cross-build all apps"
  # gate), link that archive instead of recompiling the ~180 universal
  # first-party sources (ra8_core / ra8_hal / ra8_net_pal / ra8_usb_pal /
  # board / ra8_secure_app) into THIS executable -- they are compiled once for
  # the whole cross-build. --whole-archive pulls every member object (so the
  # link is identical to compiling the sources in) and the toolchain's
  # --gc-sections then prunes the unused ones, yielding the same final ELF
  # sections. The archive is board-independent code + the ek_ra8d2 board, and
  # is built for the RA8D2 (Cortex-M85, fpv5-sp-d16, no device define) with
  # TrustZone OFF and the placeholder crypto OFF, so an app is eligible only
  # when its own config matches: any other config falls back to the normal
  # per-source compile so its objects stay correct and its gates (e.g. the
  # tz_nsc_cgc_usb SG-veneer offsets) stay meaningful. In particular the RA8P1
  # tier (cmake/toolchain-ra8p1.cmake) builds the SAME shared sources with a
  # DIFFERENT device (-DRA8_DEVICE_RA8P1 -> ra8_npu_loader.c and register
  # bases change) AND a different FP ABI (double-precision fpv5-d16), so its
  # objects are symbol- and ABI-incompatible with this RA8D2 archive -- it is
  # excluded by the device-define check below (those apps set no BOARD, so the
  # board check alone would wrongly admit them).
  set(_ra8_shared_archive "$ENV{RA8_SHARED_LIB_ARCHIVE}")
  set(_ra8_use_shared_archive FALSE)
  if(_ra8_shared_archive
     AND EXISTS "${_ra8_shared_archive}"
     AND _RA8_APP_BOARD STREQUAL "ek_ra8d2"
     AND NOT RA8_TRUSTZONE_ENABLE
     AND NOT RA8_INSECURE_STUB_CRYPTO
     AND NOT CMAKE_C_FLAGS MATCHES "RA8_DEVICE_RA8P1"
  )
    set(_ra8_use_shared_archive TRUE)
    # Drop the universal set from this app's own compile; the archive
    # supplies those objects. NSC (per-app subsets / -mcmse) and the extra
    # per-app libraries + SOUP TUs are NOT in the archive and stay here.
    set(_ra8_lib_core "")
    set(_ra8_lib_hal "")
    set(_ra8_lib_net_pal "")
    set(_ra8_lib_usb_pal "")
    set(_ra8_lib_board "")
    set(_ra8_secure_app "")
    # ~150 apps also name a universal-set library (usually
    # ra8_board_ek_ra8d2, some ra8_core / ra8_hal / ra8_usb_pal /
    # ra8_net_pal) explicitly in LIBS, which globbed its sources into
    # _ra8_lib_extra above -- a SECOND copy that would multiply-define
    # against the archive. Filter those exact universal source trees back
    # out of the extra list (their objects come from the archive; the
    # include paths the LIBS loop added stay). OFF_TARGET_LIBS is never a
    # universal library, so _ra8_lib_extra_off_target needs no filtering.
    foreach(
      _ra8_univ_frag
      "/libs/ra8_core/src/"
      "/libs/ra8_hal/src/"
      "/libs/ra8_net_pal/src/"
      "/libs/ra8_usb_pal/src/"
      "/libs/ra8_board_${_RA8_APP_BOARD}/src/"
      "/libs/ra8_secure_app/src/"
    )
      list(
        FILTER
        _ra8_lib_extra
        EXCLUDE
        REGEX
        "${_ra8_univ_frag}"
      )
    endforeach()
  endif()

  add_executable(
    ${_ra8_elf}
    ${_ra8_src}
    ${_ra8_lib_core}
    ${_ra8_lib_hal}
    ${_ra8_lib_net_pal}
    ${_ra8_lib_usb_pal}
    ${_ra8_lib_nsc}
    ${_ra8_lib_board}
    ${_ra8_secure_app}
    ${_ra8_lib_extra}
    ${_ra8_lib_extra_off_target}
  )

  if("tflite_micro" IN_LIST _RA8_APP_USES)
    set_target_properties(${_ra8_elf} PROPERTIES LINKER_LANGUAGE CXX)
  else()
    set_target_properties(${_ra8_elf} PROPERTIES LINKER_LANGUAGE C)
  endif()

  # Libraries whose implementation now lives in Zig contribute no C objects to
  # the command above. Cross-build and link their archives before anything
  # else touches the target, so a missing archive is a link error rather than
  # a quietly dropped implementation.
  foreach(_ra8_use ${_RA8_APP_USES})
    string(TOUPPER "${_ra8_use}" _ra8_use_up)
    get_property(_ra8_port_archive GLOBAL PROPERTY RA8_${_ra8_use_up}_PORT_ARCHIVE)
    if(_ra8_port_archive)
      add_dependencies(${_ra8_elf} ${_ra8_port_archive})
      target_link_libraries(
        ${_ra8_elf} PRIVATE -Wl,--whole-archive $<TARGET_FILE:${_ra8_port_archive}>
                            -Wl,--no-whole-archive
      )
    endif()
  endforeach()

  _ra8_app_link_zig_libraries(${_ra8_elf})

  if(NOT _RA8_APP_NO_NSC)
    cmake_language(
      DEFER
      DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
      CALL _ra8_app_attach_zig_nsc "${_ra8_elf}" "${_RA8_APP_NSC_SRCS}" "${_RA8_APP_BOARD}"
    )
  endif()

  if(_ra8_use_shared_archive)
    target_link_libraries(
      ${_ra8_elf} PRIVATE -Wl,--whole-archive ${_ra8_shared_archive} -Wl,--no-whole-archive
    )
    set_property(
      TARGET ${_ra8_elf}
      APPEND
      PROPERTY LINK_DEPENDS ${_ra8_shared_archive}
    )
  endif()

  if(_ra8_lib_extra_off_target)
    set_source_files_properties(
      ${_ra8_lib_extra_off_target} PROPERTIES COMPILE_DEFINITIONS "RA8_OFF_TARGET"
    )
  endif()

  # Per-TU options for the vendored SOUP decoders (cmake/ra8_app/vendored.cmake).
  _ra8_app_vendored_flags()

  ra8_target_enable_project_warnings(${_ra8_elf} STACK_USAGE_BYTES ${_RA8_APP_STACK_BYTES})

  # Fail-closed check: ensure no host-only port/posix sources enter target firmware
  foreach(_ra8_src IN LISTS _RA8_APP_SOURCES)
    if(_ra8_src MATCHES "port/posix")
      message(FATAL_ERROR "Target firmware application ${_RA8_APP_NAME} attempted to link "
                          "host-only port/posix source: ${_ra8_src}"
      )
    endif()
  endforeach()

  # -ffreestanding: this is bare metal. There is no hosted C environment here --
  # no OS, no process, no exit status, and `main` is reached from
  # Reset_Handler, not from a C runtime that has a return value to hand
  # anywhere. Saying so is what lets the entry point be `void main(void)`
  # (libs/ra8_core/inc/ra8_boot_entry.h): in a freestanding implementation the
  # standard leaves the startup function's name and type implementation-defined,
  # whereas a hosted one pins `main` to `int` and both GCC and clang enforce
  # that. The M33 CPU1 image below has always been built this way; the M85 lane
  # was not, which is why 208 app files used to carry a local
  # `#pragma GCC diagnostic ignored "-Wmain"` to silence the contradiction
  # instead of resolving it.
  #
  # The flag and the `void` entry point travel together: drop it and every
  # firmware main.c stops compiling.
  target_compile_options(${_ra8_elf} PRIVATE -ffreestanding -fshort-enums)
  target_compile_definitions(${_ra8_elf} PRIVATE RA8_FREESTANDING)

  if(RA8_TRUSTZONE_ENABLE)
    target_compile_definitions(${_ra8_elf} PRIVATE RA8_TRUSTZONE_ENABLE)
    target_compile_options(${_ra8_elf} PRIVATE -mcmse)
    target_link_options(${_ra8_elf} PRIVATE -mcmse)
  endif()

  # Compile the insecure placeholder crypto only when explicitly opted in
  # (the fail-closed crypto gate). Left OFF, the guarded #else branches fail closed.
  if(RA8_INSECURE_STUB_CRYPTO)
    target_compile_definitions(${_ra8_elf} PRIVATE RA8_INSECURE_STUB_CRYPTO)
  endif()

  # A mixed app target contains both first-party and vendored translation
  # units. Measured vendor exceptions are attached per source above; reject a
  # target-wide -Wno-error so one dependency cannot weaken every app source.
  ra8_target_reject_warning_demotions(${_ra8_elf})

  target_include_directories(
    ${_ra8_elf}
    PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/inc
            ${CMAKE_CURRENT_SOURCE_DIR}/src
            ${RA8_REPO_ROOT}/arch/armv8m/inc
            ${RA8_REPO_ROOT}/arch
            ${RA8_REPO_ROOT}/libs/ra8_core/inc
            ${RA8_REPO_ROOT}/soc/ra8/inc
            ${RA8_REPO_ROOT}/soc/ra8/boot/inc
            ${RA8_REPO_ROOT}/libs/ra8_hal/inc
            ${RA8_REPO_ROOT}/libs/ra8_net_pal/inc
            ${RA8_REPO_ROOT}/libs/ra8_usb_pal/inc
            ${RA8_REPO_ROOT}/libs/ra8_nsc/inc
            ${RA8_REPO_ROOT}/libs/ra8_secure_app/inc
            # The neutral fw_if_* port contracts. The board umbrella publishes
            # the board's clock profile, which is written against fw_if_clock.h,
            # so every app that speaks board coordinates needs this on the path.
            ${RA8_REPO_ROOT}/libs/if/inc
            ${_ra8_board_dir}/inc
            ${_ra8_lib_inc}
            ${_ra8_extra_inc}
  )

  # Each middleware <m> ships a board-port interface library <m>_port_<bus>
  # that carries the RA-specific bridge headers; link it alongside the core.
  set(_ra8_port_lib_threadx "")
  set(_ra8_port_lib_usbx usbx_port_ra8_usb)
  set(_ra8_port_lib_netxduo netxduo_port_ra8_eth)
  set(_ra8_port_lib_mbedtls mbedtls_port_ra8_config)
  set(_ra8_port_lib_levelx levelx_port_ra8_xspi)
  set(_ra8_port_lib_nimble nimble_port_threadx)
  set(_ra8_port_lib_esp_hosted esp_hosted_port_ra8_spi)

  # Link the middleware interface libraries + pull in their bridge sources.
  foreach(_ra8_use ${_RA8_APP_USES})
    string(TOUPPER "${_ra8_use}" _ra8_use_up)
    if(TARGET ${_ra8_use})
      target_link_libraries(${_ra8_elf} PRIVATE ${_ra8_use})
    endif()
    if(_ra8_port_lib_${_ra8_use} AND TARGET ${_ra8_port_lib_${_ra8_use}})
      target_link_libraries(${_ra8_elf} PRIVATE ${_ra8_port_lib_${_ra8_use}})
    endif()
    get_property(_ra8_port GLOBAL PROPERTY RA8_${_ra8_use_up}_PORT_SOURCES)
    if(_ra8_port)
      target_sources(${_ra8_elf} PRIVATE ${_ra8_port})
    endif()
    # A port whose bridge is partly Zig names those archives in
    # RA8_<USE>_PORT_ZIG_LIBS; link each one built for this image's M85.
    get_property(_ra8_port_zig GLOBAL PROPERTY RA8_${_ra8_use_up}_PORT_ZIG_LIBS)
    foreach(_ra8_port_zig_lib ${_ra8_port_zig})
      if(NOT TARGET ${_ra8_elf}_zig_${_ra8_port_zig_lib}_cortex_m85)
        ra8_link_zig_library_for_cpu(
          TARGET
          ${_ra8_elf}
          LIB
          ${_ra8_port_zig_lib}
          CPU
          cortex_m85
          FLOAT
          hard
        )
      endif()
    endforeach()
  endforeach()
  target_link_libraries(${_ra8_elf} PRIVATE gcc)

  # -L: the board map finds ra8_app_pre_text.ld, generated below into this
  # app's build dir, by bare name off the linker's search path.
  target_link_options(
    ${_ra8_elf}
    PRIVATE
    -T${_ra8_linker}
    -L${CMAKE_CURRENT_BINARY_DIR}
    -Wl,--Map=${_RA8_APP_NAME}.map
  )

  # The board camera adapter reaches ra8_io's I2C facade through WEAK
  # references (libs/ra8_board_ek_ra8d2/src/internal/hal.zig), so an app
  # without ra8_io still links. A weak undefined reference does not pull an
  # archive member, though, so an app that asks for the camera and makes no
  # strong call into ra8_io of its own (camera_capture) linked both as NULL:
  # ra8_board_camera_i2c_ops answered not_supported and the sensor was never
  # probed (RA8FW-1025). Force them in for every ra8_camera app, the same way
  # cmake/threadx.cmake forces _tx_timer_interrupt.
  if("ra8_camera" IN_LIST _RA8_APP_LIBS)
    target_link_options(
      ${_ra8_elf} PRIVATE -Wl,--undefined=ra8_io_i2c_bus_bind_riic
      -Wl,--undefined=ra8_io_i2c_bus_as_ops
    )
  endif()
  if("ra8_io" IN_LIST _RA8_APP_LIBS)
    target_link_options(
      ${_ra8_elf}
      PRIVATE
      -Wl,--undefined=ra8_io_stream_uart_init
      -Wl,--undefined=ra8_io_i2c_bus_bind_i3c_compat
      -Wl,--undefined=ra8_io_i2c_bus_bind_riic
      -Wl,--undefined=ra8_io_i2c_bus_as_ops
    )
  elseif("ra8_io_bus" IN_LIST _RA8_APP_LIBS)
    target_link_options(
      ${_ra8_elf}
      PRIVATE
      -Wl,--undefined=ra8_io_i2c_bus_bind_i3c_compat
      -Wl,--undefined=ra8_io_i2c_bus_bind_riic
      -Wl,--undefined=ra8_io_i2c_bus_as_ops
    )
  endif()
  if(_ra8_ld_base)
    set_target_properties(
      ${_ra8_elf}
      PROPERTIES
        LINK_DEPENDS
        "${_ra8_linker};${_ra8_ld_base};${_ra8_ld_pre_text};${_ra8_ld_pre_memory};${_ra8_ld_extra_deps}"
    )
  else()
    set_target_properties(
      ${_ra8_elf}
      PROPERTIES LINK_DEPENDS
                 "${_ra8_linker};${_ra8_ld_pre_text};${_ra8_ld_pre_memory};${_ra8_ld_extra_deps}"
    )
  endif()

  add_custom_command(
    TARGET ${_ra8_elf}
    POST_BUILD
    COMMAND ${CMAKE_OBJCOPY} -O ihex $<TARGET_FILE:${_ra8_elf}> ${_RA8_APP_NAME}.hex
    COMMAND ${CMAKE_OBJCOPY} -O binary $<TARGET_FILE:${_ra8_elf}> ${_RA8_APP_NAME}.bin
    COMMAND ${CMAKE_SIZE} $<TARGET_FILE:${_ra8_elf}>
    COMMENT "Generating ${_RA8_APP_NAME}.hex / .bin and showing size"
  )
endmacro()

# ============================================================================
# ra8_add_cpu1_image() -- embed a Cortex-M33 (CPU1) image into an M85 (CPU0) ELF
# ============================================================================
# Builds a second, freestanding Cortex-M33 executable from SOURCES, objcopies it
# to a raw .bin, repacks that as a relocatable `.cpu1_image` object, and links it
# into PARENT (the M85 app .elf). The app's linker_script.ld must pin
# `.cpu1_image` at ORIGIN(MRAM_CPU1) (0x020C0000) so a single SWD flash drops
# both cores' images. The M33 firmware exports `cpu1_reset_handler` and an
# 8-entry vector table at 0x020C0000; `ra8_cpu1_release()` (HUM Ch 2.9.1) starts
# it at runtime. Both RA8D2 cores are single-precision FP (fpv5-sp-d16).
#
# Generalises the copy-pasted second-executable + objcopy recipe so any app opts
# in an M33 image with one call. Cross-build only: on the host
# (RA8_OFF_TARGET / __APPLE__) there is no arm-none-eabi toolchain, so this is
# a no-op and the host test suite keeps building the M85 side alone.
#
# Usage:
#   ra8_add_cpu1_image(
#     PARENT   blink_m33            # M85 app target base name (-> <PARENT>.elf)
#     NAME     blink_m33_cpu1       # CPU1 target base name (-> <NAME>.elf/.bin)
#     SOURCES  src/cpu1_main.c      # M33 sources (relative to the app dir)
#     LINKER   linker_script_cpu1.ld  # optional; defaults to this name
#     INCLUDES ${EXTRA_INC} ...     # optional extra include dirs
#   )
# The Cortex-M33 first-party warning / stack-usage profile, in ONE place.
#
# ra8_add_cpu1_image() applies it per-source to the sources it owns, and
# ra8_cpu1_add_first_party_sources() applies the SAME list to the first-party
# translation units an app bolts onto a CPU1 image. Spelled as a list so no
# line runs past the 100-column limit; COMPILE_OPTIONS takes the ;-separated
# list set() builds from these arguments.
#
# Keep it in step with cmake/ra8_warnings.cmake (the M85 equivalent), and keep
# both callers below taking their flags from this one function. The checker
# that used to hold that parity was retired with the C-era gates (RA8FW-372);
# the compiler flags themselves are the bar now.
function(ra8_cpu1_warning_profile _out_var)
  set(${_out_var}
      -Wall
      -Wextra
      -Werror
      # Was the one flag the M85 first-party set carried and this list did not,
      # while the comment above claimed the two were kept in step. Every
      # profiled CPU1 translation unit on both dual-core images compiles clean
      # under it, so the bar moved up to the claim rather than the claim down.
      -Wconversion
      -Wcast-qual
      -Wcast-align
      -Wdouble-promotion
      -Wformat=2
      -Wpointer-arith
      -Wshadow
      -Wundef
      -Wvla
      -Wwrite-strings
      -Wbad-function-cast
      -Wmissing-declarations
      -Wmissing-prototypes
      -Wnested-externs
      -Wold-style-definition
      -Wredundant-decls
      -Wstrict-prototypes
      -Wduplicated-branches
      -Wduplicated-cond
      -Wformat-overflow=2
      -Wformat-truncation=2
      -Wlogical-op
      -Wstack-usage=2048
      -fstack-usage
      PARENT_SCOPE
  )
endfunction()

# Bolt first-party translation units onto a CPU1 image ON the warning bar.
#
#   ra8_cpu1_add_first_party_sources(ereader_m33_cpu1.elf
#     ${RA8_REPO_ROOT}/libs/ra8_gfx/src/ra8_gfx_text.c
#   )
#
# This is the T1-09 opt-in. A plain target_sources() on a CPU1 image
# compiles the source at -mcpu=cortex-m33 ... -Os with NO warning flags and no
# .su stack data; this call adds the same sources AND puts the per-source
# profile on them, so an app-added first-party TU is held to exactly the bar
# the helper's own SOURCES are. Vendored SOUP must NOT come through here: it
# stays on plain target_sources(), outside the first-party bar, on purpose.
function(ra8_cpu1_add_first_party_sources _target)
  if(NOT TARGET ${_target})
    message(FATAL_ERROR "ra8_cpu1_add_first_party_sources(): no such target ${_target}")
  endif()
  if(NOT ARGN)
    message(FATAL_ERROR "ra8_cpu1_add_first_party_sources(${_target}): no sources given")
  endif()
  ra8_cpu1_warning_profile(_c1fp_warnings)
  target_sources(${_target} PRIVATE ${ARGN})
  # APPEND, so a source that already carries an app-specific flag keeps it.
  set_property(
    SOURCE ${ARGN}
    APPEND
    PROPERTY COMPILE_OPTIONS ${_c1fp_warnings}
  )
endfunction()

# Compile one freestanding Cortex-M33 Zig source unit (e.g. src/cpu1_main.zig)
# into a standalone object file and return its path.
function(_ra8_cpu1_zig_source_object _zig_src _out_obj)
  if(NOT RA8_ZIG_EXECUTABLE)
    message(
      FATAL_ERROR
        "ra8: ${_zig_src} is a Zig CPU1 unit but no zig binary was found on PATH."
    )
  endif()
  get_filename_component(_stem "${_zig_src}" NAME_WE)
  string(SHA256 _src_hash "${_zig_src}")
  string(SUBSTRING "${_src_hash}" 0 8 _src_tag)
  set(_obj_dir "${CMAKE_CURRENT_BINARY_DIR}/zig/cpu1")
  set(_obj "${_obj_dir}/${_src_tag}_${_stem}.o")
  get_property(_declared DIRECTORY PROPERTY "ra8_cpu1_zig_${_src_tag}_${_stem}")
  if(NOT _declared)
    set_property(DIRECTORY PROPERTY "ra8_cpu1_zig_${_src_tag}_${_stem}" ON)
    file(GLOB_RECURSE _zig_deps CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/src/*.zig")
    set(_zig_target "thumb-freestanding-eabihf")
    set(_zig_cpu "cortex_m33+fp_armv8d16sp")
    add_custom_command(
      OUTPUT "${_obj}"
      COMMAND ${CMAKE_COMMAND} -E make_directory "${_obj_dir}"
      COMMAND
        ${CMAKE_COMMAND} -E env "${RA8_ZIG_EXECUTABLE}" build-obj -target ${_zig_target} -mcpu
        ${_zig_cpu} -O ${RA8_ZIG_OPTIMIZE} -fno-unwind-tables -Mroot=${_zig_src} --cache-dir
        "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache" -femit-bin=${_obj}
      DEPENDS ${_zig_src} ${_zig_deps}
      COMMENT "Building Zig CPU1 unit ${_stem}.zig for ${_zig_target} ${_zig_cpu}"
      VERBATIM
    )
    set_source_files_properties("${_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
  endif()
  set(${_out_obj}
      "${_obj}"
      PARENT_SCOPE
  )
endfunction()

function(ra8_add_cpu1_image)
  cmake_parse_arguments(
    C1
    ""
    "PARENT;NAME;LINKER"
    "SOURCES;INCLUDES"
    ${ARGN}
  )

  # Host build: no cross toolchain, so skip the M33 image entirely.
  if(NOT (CMAKE_C_COMPILER_ID STREQUAL "GNU" AND CMAKE_SYSTEM_NAME STREQUAL "Generic"))
    return()
  endif()
  if(NOT C1_PARENT)
    message(FATAL_ERROR "ra8_add_cpu1_image(): PARENT (the M85 app target) is required")
  endif()
  if(NOT C1_NAME)
    set(C1_NAME ${C1_PARENT}_cpu1)
  endif()
  if(NOT C1_LINKER)
    set(C1_LINKER linker_script_cpu1.ld)
  endif()

  # App dir if present, else the shared M33 map in the board layer. Eight apps
  # carried a byte-identical linker_script_cpu1.ld (RA8FW-309); the fallback lets them
  # build from one source. Only an app whose M33 image genuinely diverges -- the
  # two that park a working-set arena in external SDRAM -- keeps its own copy.
  #
  # The board is spelled out rather than derived: a CPU1 image is an RA8D2
  # feature (this helper already pins MRAM_CPU1 at 0x020C0000 and builds for
  # cortex-m33), and the same board layer already owns cpu1_memory_map.cmake,
  # which is where the windows in that script come from.
  if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${C1_LINKER}")
    set(_c1_ld ${CMAKE_CURRENT_SOURCE_DIR}/${C1_LINKER})
  else()
    set(_c1_ld ${RA8_REPO_ROOT}/libs/ra8_board_ek_ra8d2/ld/${C1_LINKER})
  endif()
  # When an app's CPU1 entry or companion .c has been ported to a sibling
  # .zig file, compile the .zig unit directly into a Cortex-M33 object so the
  # app's CMakeLists.txt stub keeps its declared SOURCES unchanged.
  set(_c1_c_srcs "")
  set(_c1_zig_objs "")
  foreach(_s ${C1_SOURCES})
    if(_s MATCHES "\\.c$")
      string(REGEX REPLACE "\\.c$" ".zig" _s_zig "${_s}")
      if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${_s}"
         AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${_s_zig}"
      )
        set(_s "${_s_zig}")
      endif()
    endif()
    if(_s MATCHES "\\.zig$")
      _ra8_cpu1_zig_source_object("${CMAKE_CURRENT_SOURCE_DIR}/${_s}" _c1_zig_obj)
      list(APPEND _c1_zig_objs "${_c1_zig_obj}")
    else()
      list(APPEND _c1_c_srcs "${CMAKE_CURRENT_SOURCE_DIR}/${_s}")
    endif()
  endforeach()

  # The M33 image: -mcpu=cortex-m33, no M85 startup (own cpu1_reset_handler),
  # freestanding, size-optimised to fit the 256 KiB MRAM_CPU1 region.
  add_executable(${C1_NAME}.elf ${_c1_c_srcs} ${_c1_zig_objs})
  set_target_properties(${C1_NAME}.elf PROPERTIES LINKER_LANGUAGE C)
  target_compile_definitions(${C1_NAME}.elf PRIVATE RA8_BUILD_FOR_CPU1 RA8_FREESTANDING)
  # The freestanding runtime primitives (memcpy / memset / str* / abs) are Zig
  # now. The M33 image links ra8_core's archive built for its own core
  # rather than the M85 one the main expansion registers, because the compiler
  # emits calls to these names from ordinary struct assignment and they have
  # to be present in this image's own instruction set.
  ra8_link_zig_library_for_cpu(
    TARGET
    ${C1_NAME}.elf
    LIB
    ra8_core
    CPU
    cortex_m33
    FLOAT
    hard
  )
  ra8_link_zig_library_for_cpu(
    TARGET
    ${C1_NAME}.elf
    LIB
    ra8_arch
    DIR
    arch/armv8m
    CPU
    cortex_m33
    FLOAT
    hard
  )
  target_compile_options(
    ${C1_NAME}.elf
    PRIVATE -mcpu=cortex-m33
            -mthumb
            -mfloat-abi=hard
            -mfpu=fpv5-sp-d16
            -ffreestanding
            -fno-builtin
            -fshort-enums
            -Os
            -g3
  )

  # The per-app Cortex-M33 entry (the helper's own SOURCES, e.g. cpu1_main.c)
  # was escaping the project warning / -Werror / stack-usage bar that every
  # M85 TU receives via ra8_target_enable_project_warnings(): this recipe set
  # only the cpu flags + -Os, so half the dual-core product compiled with zero
  # of -Wall / -Wextra / -Werror / -Wshadow / -Wstack-usage and the M33 side
  # emitted no .su stack data. Apply the same first-party warning set the M85
  # build uses (kept in step with cmake/ra8_warnings.cmake) plus -Wstack-usage
  # + -fstack-usage so cpu1_main.c is held to the same safety bar and feeds the
  # .su aggregator (scripts/checks/stack_usage_check.py).
  #
  # Applied PER-SOURCE to the helper SOURCES -- NOT target-level -- on purpose:
  # an app may bolt extra translation units onto the CPU1 elf with its own
  # target_sources() (e.g. compile_on_m33 adds the rabook XHTML pipeline plus
  # vendored dependency sources with their own -w). A target-level -Werror
  # would force those onto the first-party bar (and -Wstack-usage onto the
  # multi-KiB XHTML walker frames), reddening the build. Per-source scoping
  # holds the lines this helper owns to the bar without touching the app's
  # bolted-on sources. TODO(T1-09): extend the bar to app-added first-party M33
  # TUs (ra8_gfx / ra8_ipc / ra8_rabook on the M33 side) via per-source opt-in in
  # those apps' own CMakeLists; those TUs are still -Werror-gated in the M85
  # builds where they are also compiled.
  # CPU1 images an app hand-rolls with its own add_executable() +
  # -mcpu=cortex-m33 instead of this helper (cpu1_pingpong, cpu1_pingpong_ipc)
  # give NO source the profile, cpu1_main.c included.
  # The extended warning profile, spelled as a list so no single line runs
  # past the 100-column limit. COMPILE_OPTIONS takes a ;-separated list,
  # which is exactly what set() builds from these arguments.
  if(_c1_c_srcs)
    ra8_cpu1_warning_profile(_c1_warnings)
    set_source_files_properties(${_c1_c_srcs} PROPERTIES COMPILE_OPTIONS "${_c1_warnings}")
  endif()
  target_link_options(
    ${C1_NAME}.elf
    PRIVATE
    -mcpu=cortex-m33
    -mthumb
    -mfloat-abi=hard
    -mfpu=fpv5-sp-d16
    -nostdlib
    -T${_c1_ld}
    -Wl,--Map=${C1_NAME}.map
    -Wl,--gc-sections
  )
  target_link_libraries(${C1_NAME}.elf PRIVATE gcc)
  # The CPU1 image links NO ra8_hal, but it may INCLUDE the freestanding-clean
  # PORT headers so an M33 image drives a pin through a HAL primitive
  # (ra8_pcntr.h -> ra8_port_regs.h) instead of hand-rolling raw MMIO. Only
  # header-only accessors reach the M33 this way; nothing is
  # compiled or linked from ra8_hal/src. IMPORTANT: keep this an include path,
  # not a link -- a future dev must add ONLY freestanding-clean headers here
  # (ra8_pcntr.h / ra8_port_regs.h + the ra8_core/inc enums they pull). A HAL
  # header that includes ra8_log.h / ra8_check.h / the pin-validator is NOT
  # freestanding and must never be reached from a CPU1 TU.
  #
  # The board directory is on this path for one header:
  # ra8_board_ek_ra8d2_dualcore.h, which states where the two cores meet. An
  # app's shared header names those constants and is
  # included by BOTH images, so the M33 side has to be able to resolve it.
  # It pulls in nothing but <stdint.h> and ra8_err.h, which is the bar. The
  # rest of the board headers are merely REACHABLE, not included: adding an
  # include of one that is not freestanding is the same mistake as above.
  target_include_directories(
    ${C1_NAME}.elf
    PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/inc
            ${CMAKE_CURRENT_SOURCE_DIR}/src
            ${RA8_REPO_ROOT}/arch/armv8m/inc
            ${RA8_REPO_ROOT}/arch
            ${RA8_REPO_ROOT}/libs/ra8_core/inc
            ${RA8_REPO_ROOT}/soc/ra8/inc
            ${RA8_REPO_ROOT}/libs/ra8_hal/inc
            ${_ra8_board_dir}/inc
            ${C1_INCLUDES}
  )
  set_target_properties(${C1_NAME}.elf PROPERTIES LINK_DEPENDS ${_c1_ld})
  add_custom_command(
    TARGET ${C1_NAME}.elf
    POST_BUILD
    COMMAND ${CMAKE_OBJCOPY} -O ihex $<TARGET_FILE:${C1_NAME}.elf> ${C1_NAME}.hex
    COMMAND ${CMAKE_OBJCOPY} -O binary $<TARGET_FILE:${C1_NAME}.elf> ${C1_NAME}.bin
    COMMAND ${CMAKE_SIZE} $<TARGET_FILE:${C1_NAME}.elf>
    COMMENT "Generating ${C1_NAME}.hex / .bin (Cortex-M33 image) and showing size"
  )

  # Repack the CPU1 .bin as a relocatable `.cpu1_image` object and link it into
  # PARENT; the app linker script pins `.cpu1_image` at ORIGIN(MRAM_CPU1) so one
  # .hex spans MRAM (0x02000000) and MRAM_CPU1 (0x020C0000).
  set(_c1_bin ${CMAKE_CURRENT_BINARY_DIR}/${C1_NAME}.bin)
  set(_c1_obj ${CMAKE_CURRENT_BINARY_DIR}/${C1_NAME}_blob.o)
  add_custom_command(
    OUTPUT ${_c1_obj}
    COMMAND ${CMAKE_OBJCOPY} -I binary -O elf32-littlearm -B arm --rename-section
            .data=.cpu1_image,alloc,load,readonly,contents ${_c1_bin} ${_c1_obj}
    DEPENDS ${C1_NAME}.elf
    WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}
    COMMENT "Packing ${C1_NAME}.bin as relocatable .cpu1_image object"
  )
  target_sources(${C1_PARENT}.elf PRIVATE ${_c1_obj})
  set_source_files_properties(${_c1_obj} PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
  add_dependencies(${C1_PARENT}.elf ${C1_NAME}.elf)
endfunction()
