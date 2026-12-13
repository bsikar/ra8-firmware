# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# ra8_add_ns_image(): the Non-Secure half of a dual-image TrustZone product.
#
# ra8_add_app() scaffolds a single image well. The moment a product needs two,
# the author has had to hand-write the same ~108 lines in every app: the CMSE
# import-library handshake at both ends, the NS target's warning profile, the
# build ordering, and the objcopy-twice plus merge_ihex staple with its
# --remove-section=.option_setting* flag.
#
# Two of those were not merely repetitive, they were wrong per app:
#
#   * The NS image is a raw add_executable, so it compiled WITHOUT
#     -Wall/-Wextra/-Werror unless the author remembered one extra line. A
#     discarded [[nodiscard]] ra8_err_t on half the product could not fail the
#     build. Here the profile is applied by construction.
#   * The import library is written by the Secure link as a side effect of
#     --out-implib and then named as a bare positional link argument on the NS
#     target, which CMake cannot see. add_dependencies orders the two targets
#     but declares no rule for the FILE, so a clean `ninja <app>_ns.elf` dies
#     with "missing and no known rule to make it" and only succeeds if the
#     Secure image happens to have been built first. Declaring it as a
#     BYPRODUCT of the Secure link gives the generator the rule it needs.
#
# Usage:
#
#   ra8_add_ns_image(
#     SECURE_TARGET ra8d2-ereader.elf
#     NAME          ra8d2-ereader_ns
#     [XIP]                        # run NS text from OSPI instead of SRAM
#     STACK_BYTES   2200
#     SOURCES       src/ns_main.c ...
#     INCLUDES      ...
#     DEFINES       ...
#     LINK_LIBS     threadx_ns
#     MERGED_HEX    ra8d2-ereader.hex
#   )
#
# The linker script is generated from the board template rather than named by
# the caller: ns_image.ld.in, with the read-only home chosen by XIP (#759
# item 2). LINKER is still accepted and overrides the generated script, for an
# app whose layout the template does not express -- the point is that doing so
# becomes a deliberate act with a reason.

include_guard(GLOBAL)

# ra8_ns_linker_script(<out-var> NAME <target-name> [XIP])
#
# Configures the board's NS linker-script template into the build tree and sets
# <out-var> to the generated path. The two layouts differ on one axis -- where
# .text lives -- so that axis is the substitution and the section list is shared
# rather than forked.
#
# A separate function because secure_boot_ns_hil links its NS image by hand (it
# has no CMSE veneers to hand over, so ra8_add_ns_image() does not fit) and must
# still get the same script rather than a third fork.
function(ra8_ns_linker_script _out)
  cmake_parse_arguments(_LD "XIP" "NAME" "" ${ARGN})
  if(NOT _LD_NAME)
    message(FATAL_ERROR "ra8_ns_linker_script(): NAME is required")
  endif()

  set(_ns_ld_dir ${RA8_REPO_ROOT}/libs/ra8_board_ek_ra8d2/ld)
  include(${_ns_ld_dir}/ns_memory_map.cmake)

  if(_LD_XIP)
    set(RA8_NS_ROM_NAME NS_XIP)
    set(RA8_NS_ROM_ORIGIN ${RA8_NS_OSPI_ORIGIN})
    set(RA8_NS_ROM_LENGTH ${RA8_NS_OSPI_LENGTH})
    set(RA8_NS_ROM_COMMENT
        "Execute-in-place home: OSPI flash Non-secure alias (bit[28] = 1)."
    )
    set(RA8_NS_VECTOR_REGION NS_XIP)
    # VMA == LMA: the M85 fetches NS instructions straight from flash.
    set(RA8_NS_TEXT_PLACE "> NS_XIP")
    set(RA8_NS_DATA_PLACE "> NS_SRAM_RUN AT > NS_XIP")
    set(RA8_NS_MODE_DOC
        "This target runs EXECUTE-IN-PLACE: .ns_vectors/.text/.rodata/.ARM.exidx live in OSPI at VMA == LMA, and ns_reset_handler copies only .data into SRAM. The Secure boot arms XIP and BLXNS-es; it does not copy the image."
    )
  else()
    set(RA8_NS_ROM_NAME NS_LOAD)
    set(RA8_NS_ROM_ORIGIN ${RA8_NS_MRAM_ORIGIN})
    set(RA8_NS_ROM_LENGTH ${RA8_NS_MRAM_LENGTH})
    set(RA8_NS_ROM_COMMENT
        "Load home in Secure MRAM (flasher writes physical MRAM here)."
    )
    set(RA8_NS_VECTOR_REGION NS_SRAM_RUN)
    # VMA in SRAM2, LMA in MRAM: the Secure boot copies LMA->VMA before BLXNS.
    set(RA8_NS_TEXT_PLACE "> NS_SRAM_RUN AT > NS_LOAD")
    set(RA8_NS_DATA_PLACE "> NS_SRAM_RUN AT > NS_LOAD")
    set(RA8_NS_MODE_DOC
        "This target runs from SRAM: the Secure boot copies the whole NS image MRAM->SRAM2 (Non-secure alias) after SRAMSABAR2 marks SRAM2 Non-secure, then BLXNS-es to the reset vector."
    )
  endif()

  set(_script ${CMAKE_CURRENT_BINARY_DIR}/${_LD_NAME}_ns_image.ld)
  configure_file(${_ns_ld_dir}/ns_image.ld.in ${_script} @ONLY)
  set(${_out} ${_script} PARENT_SCOPE)
endfunction()

# The NS image's `.ns_rot_header` record as a Zig object (RA8FW-639; the C it
# replaces was ns/ra8_ns_rot_header.c). Built once per binary dir for this
# toolchain's core. The unit imports the Secure verifier's register constants
# as `tz_regs` because ns/ cannot reach ../src by relative import; the Zig
# graph (tests/zig_build_graph/ns_image.zig rotHeaderObject) builds it the
# same way.
function(ra8_ns_rot_header_object _out)
  if(NOT COMMAND _ra8_zig_target_for_toolchain)
    include("${RA8_REPO_ROOT}/cmake/ra8_app/zig_libs.cmake")
  endif()
  if(NOT RA8_ZIG_EXECUTABLE)
    message(FATAL_ERROR "ra8: the NS RoT header is a Zig object but no zig binary was found on PATH. "
                        "Install the pinned toolchain (scripts/dev/setup_python.sh) before configuring an NS image."
    )
  endif()
  _ra8_zig_target_for_toolchain(_zig_target _zig_cpu)
  set(_lib ${RA8_REPO_ROOT}/libs/ra8_tz_secure_boot)
  set(_dir "${CMAKE_CURRENT_BINARY_DIR}/zig/ns_rot_header/${_zig_cpu}")
  set(_object "${_dir}/ra8_ns_rot_header.o")
  get_property(_declared DIRECTORY PROPERTY "ra8_ns_rot_header_${_zig_cpu}")
  if(NOT _declared)
    set_property(DIRECTORY PROPERTY "ra8_ns_rot_header_${_zig_cpu}" ON)
    set(_flags -target ${_zig_target} -mcpu ${_zig_cpu} -O ${RA8_ZIG_OPTIMIZE} -fno-unwind-tables)
    add_custom_command(
      OUTPUT ${_object}
      COMMAND ${CMAKE_COMMAND} -E make_directory ${_dir}
      COMMAND
        ${RA8_ZIG_EXECUTABLE} build-obj ${_flags} --dep tz_regs -Mroot=${_lib}/ns/ra8_ns_rot_header.zig
        ${_flags} -Mtz_regs=${_lib}/src/internal/regs.zig --cache-dir ${CMAKE_CURRENT_BINARY_DIR}/zig/.cache
        -femit-bin=${_object}
      DEPENDS ${_lib}/ns/ra8_ns_rot_header.zig ${_lib}/src/internal/regs.zig
      COMMENT "Building the NS RoT header for ${_zig_target} ${_zig_cpu}"
      VERBATIM
    )
    set_source_files_properties(${_object} PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
  endif()
  set(${_out}
      "${_object}"
      PARENT_SCOPE
  )
endfunction()

function(_ra8_ns_link_libgcc)
  get_property(_ns_targets DIRECTORY PROPERTY "ra8_ns_defer_libgcc")
  set_property(DIRECTORY PROPERTY "ra8_ns_defer_libgcc" "")
  foreach(_ns_target ${_ns_targets})
    set(_libgcc_iface "${_ns_target}_libgcc")
    if(NOT TARGET ${_libgcc_iface})
      add_library(${_libgcc_iface} INTERFACE)
      target_link_libraries(${_libgcc_iface} INTERFACE gcc)
    endif()
    target_link_libraries(${_ns_target} PRIVATE ${_libgcc_iface})
  endforeach()
endfunction()

function(
  _ra8_ns_zig_source_object
  _ns_name
  _source
  _stem
  _out_object
)
  if(NOT COMMAND _ra8_zig_target_for_toolchain)
    include("${RA8_REPO_ROOT}/cmake/ra8_app/zig_libs.cmake")
  endif()
  if(NOT RA8_ZIG_EXECUTABLE)
    message(
      FATAL_ERROR
        "ra8: ${_source} is a Zig source but no zig binary was found on PATH. "
        "Install the pinned toolchain (scripts/dev/setup_python.sh) before "
        "configuring an NS image that uses Zig sources."
    )
  endif()
  _ra8_zig_target_for_toolchain(_zig_target _zig_cpu)
  set(_dir "${CMAKE_CURRENT_BINARY_DIR}/zig/${_ns_name}/${_zig_cpu}")
  set(_object "${_dir}/${_stem}.o")
  set(_deps "${_source}")
  if(ARGN)
    list(APPEND _deps ${ARGN})
  endif()
  list(REMOVE_DUPLICATES _deps)
  get_property(_declared DIRECTORY PROPERTY "ra8_zig_ns_src_${_ns_name}_${_stem}_${_zig_cpu}")
  if(NOT _declared)
    set_property(DIRECTORY PROPERTY "ra8_zig_ns_src_${_ns_name}_${_stem}_${_zig_cpu}" ON)
    add_custom_command(
      OUTPUT "${_object}"
      COMMAND ${CMAKE_COMMAND} -E make_directory "${_dir}"
      COMMAND
        ${CMAKE_COMMAND} -E env "${RA8_ZIG_EXECUTABLE}" build-obj -target ${_zig_target}
        -mcpu ${_zig_cpu} -O ${RA8_ZIG_OPTIMIZE} -fno-unwind-tables -fno-compiler-rt
        "${_source}" --cache-dir "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache"
        "-femit-bin=${_object}"
      DEPENDS ${_deps}
      COMMENT "Building Zig NS unit ${_stem} for ${_zig_target} ${_zig_cpu}"
      VERBATIM
    )
    set_source_files_properties("${_object}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
  endif()
  set(${_out_object}
      "${_object}"
      PARENT_SCOPE
  )
endfunction()

function(ra8_add_ns_image)
  set(_opts XIP)
  set(_one SECURE_TARGET NAME LINKER STACK_BYTES MERGED_HEX IMPLIB)
  set(_multi SOURCES INCLUDES DEFINES LINK_LIBS COMPILE_OPTIONS LINK_OPTIONS)
  cmake_parse_arguments(_NS "${_opts}" "${_one}" "${_multi}" ${ARGN})

  foreach(_req SECURE_TARGET NAME SOURCES)
    if(NOT _NS_${_req})
      message(FATAL_ERROR "ra8_add_ns_image(): ${_req} is required")
    endif()
  endforeach()
  if(NOT TARGET ${_NS_SECURE_TARGET})
    message(
      FATAL_ERROR
        "ra8_add_ns_image(): SECURE_TARGET ${_NS_SECURE_TARGET} does not exist "
        "yet. Call ra8_add_app() for the Secure image first."
    )
  endif()
  if(_NS_LINKER AND NOT EXISTS "${_NS_LINKER}")
    message(FATAL_ERROR "ra8_add_ns_image(): LINKER ${_NS_LINKER} does not exist")
  endif()

  set(_ns_elf ${_NS_NAME}.elf)
  if(NOT _NS_IMPLIB)
    set(_NS_IMPLIB ${CMAKE_CURRENT_BINARY_DIR}/${_NS_NAME}_cmse_import.o)
  endif()
  if(NOT _NS_STACK_BYTES)
    set(_NS_STACK_BYTES 2200)
  endif()

  # ---- Secure side of the handshake ---------------------------------------
  target_link_options(
    ${_NS_SECURE_TARGET} PRIVATE -Wl,--cmse-implib -Wl,--out-implib=${_NS_IMPLIB}
  )
  # The link writes the import library itself; this records that fact for the
  # generator so the NS link has a rule for the file rather than a bare
  # positional input that only resolves by luck of build order.
  add_custom_command(
    TARGET ${_NS_SECURE_TARGET}
    POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E true
    BYPRODUCTS ${_NS_IMPLIB}
    COMMENT "CMSE import library: ${_NS_IMPLIB}"
  )

  # ---- Linker script ------------------------------------------------------
  if(NOT _NS_LINKER)
    if(_NS_XIP)
      ra8_ns_linker_script(_NS_LINKER NAME ${_NS_NAME} XIP)
    else()
      ra8_ns_linker_script(_NS_LINKER NAME ${_NS_NAME})
    endif()
  endif()

  # ---- Non-Secure image ---------------------------------------------------
  # Every NS image carries the RoT header the Secure verifier looks for at
  # k_ra8_tz_ns_rot_header_offset. It is a compiled object rather than LONG()
  # words in the linker script, so the magic comes from the verifier's own
  # constant (ra8_ns_rot_header_object() above). Added here, not asked of every
  # caller: forgetting it is an undefined g_ra8_ns_rot_header at link, which is
  # loud but pointless. The inc/ path stays for the app sources that read
  # ra8_tz_secure_boot.h.
  set(_ns_rot_dir ${RA8_REPO_ROOT}/libs/ra8_tz_secure_boot)
  ra8_ns_rot_header_object(_ns_rot_obj)
  set(_ns_exe_sources "")
  foreach(_ns_src ${_NS_SOURCES})
    if(_ns_src MATCHES "\\.zig$")
      get_filename_component(_ns_stem "${_ns_src}" NAME_WE)
      get_filename_component(_ns_src_dir "${_ns_src}" DIRECTORY)
      file(GLOB _ns_zig_deps CONFIGURE_DEPENDS "${_ns_src_dir}/*.zig")
      _ra8_ns_zig_source_object(${_NS_NAME} "${_ns_src}" "${_ns_stem}" _ns_zig_obj ${_ns_zig_deps})
      list(APPEND _ns_exe_sources "${_ns_zig_obj}")
    else()
      list(APPEND _ns_exe_sources "${_ns_src}")
    endif()
  endforeach()
  add_executable(${_ns_elf} ${_ns_exe_sources} ${_ns_rot_obj})
  target_include_directories(${_ns_elf} PRIVATE ${_ns_rot_dir}/inc)
  if(_NS_DEFINES)
    target_compile_definitions(${_ns_elf} PRIVATE ${_NS_DEFINES})
  endif()
  if(_NS_INCLUDES)
    target_include_directories(${_ns_elf} PRIVATE ${_NS_INCLUDES})
  endif()
  target_compile_options(${_ns_elf} PRIVATE -fshort-enums -ffreestanding ${_NS_COMPILE_OPTIONS})
  if(_NS_LINK_LIBS)
    target_link_libraries(${_ns_elf} PRIVATE ${_NS_LINK_LIBS})
  endif()
  # libgcc strictly last, after any direct archives and after transitive
  # INTERFACE archives such as threadx_ns -> libra8_core.a: libra8_core.a
  # provides __aeabi_unwind_cpp_pr0..2 so ld must scan it before libgcc.a
  # (whose unwind-arm.o pulls abort/__exidx_start), while deferring to the
  # end of the directory keeps any post-macro NS archives ahead of -lgcc as
  # well (matching cmake/ra8_app/zig_libs.cmake).
  set_property(DIRECTORY APPEND PROPERTY "ra8_ns_defer_libgcc" "${_ns_elf}")
  cmake_language(DEFER DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR} CALL _ra8_ns_link_libgcc)

  # The warning profile the raw add_executable does not get. This is the whole
  # reason the helper applies it rather than documenting it.
  ra8_target_enable_project_warnings(${_ns_elf} STACK_USAGE_BYTES ${_NS_STACK_BYTES})

  target_link_options(
    ${_ns_elf}
    PRIVATE
    -nostartfiles
    -T${_NS_LINKER}
    -Wl,--Map=${_NS_NAME}.map
    ${_NS_IMPLIB}
    ${_NS_LINK_OPTIONS}
  )
  set_target_properties(${_ns_elf} PROPERTIES LINK_DEPENDS "${_NS_LINKER};${_NS_IMPLIB}")
  add_dependencies(${_ns_elf} ${_NS_SECURE_TARGET})

  # ---- Staple -------------------------------------------------------------
  # --remove-section=.option_setting* on the Secure image only: the option
  # setting memory is programmed once from the Secure hex, and leaving it in
  # makes the merged record set overlap. This flag was folk knowledge repeated
  # in every dual-image app.
  if(_NS_MERGED_HEX)
    # merge_ihex is a first-party build tool whose implementation now lives in
    # Zig (epic RA8FW-335); scripts/gen/merge_ihex.py is gone. ra8_use_merge_ihex()
    # builds it for the host and orders it ahead of this target.
    include("${RA8_REPO_ROOT}/cmake/ra8_zig_tool.cmake")
    ra8_use_merge_ihex(${_ns_elf})
    add_custom_command(
      TARGET ${_ns_elf}
      POST_BUILD
      COMMAND ${CMAKE_OBJCOPY} --remove-section=.option_setting* -O ihex
              $<TARGET_FILE:${_NS_SECURE_TARGET}> ${_NS_NAME}_secure_part.hex
      COMMAND ${CMAKE_OBJCOPY} -O ihex $<TARGET_FILE:${_ns_elf}> ${_NS_NAME}_part.hex
      COMMAND $<TARGET_FILE:ra8_zig::merge_ihex> ${_NS_NAME}_secure_part.hex
              ${_NS_NAME}_part.hex ${_NS_MERGED_HEX}
      BYPRODUCTS ${_NS_NAME}_secure_part.hex ${_NS_NAME}_part.hex ${_NS_MERGED_HEX}
      VERBATIM
      COMMENT "Merging Secure + Non-Secure images into ${_NS_MERGED_HEX}"
    )
  endif()
endfunction()
