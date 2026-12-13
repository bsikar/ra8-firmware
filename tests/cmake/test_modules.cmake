# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Per-module host test consolidation helpers.
#
# Consolidates standard host unit tests registered via ra8_add_test() into one
# executable per test module/category, while preserving individual CTest case
# names and per-TU include/define isolation. Tests that require linker --wrap
# flags, strong symbol overrides of weak HAL symbols, conflicting adapter TUs,
# or custom constructor memory maps stay in RA8_STANDALONE_TESTS.

option(RA8_TEST_CONSOLIDATE "Consolidate unit tests into per-module executables" ON)

set(RA8_STANDALONE_TESTS
    test_ra8_nsc_periph_init_cov
    test_ra8_board_ra8p1_cov
    test_fw_if_fs_posix_raw
    test_ra8_crashlog
    test_ra8_exception
    test_ra8_sbrk_trap_cov
    test_ra8_ota
    test_ra8_host
    test_fw_if_fs
    test_ra8_io_stream_posix
    test_ra8_usb_role_flip
    test_ra8_flash_config_cov
)

function(ra8_test_module_for_source src_file out_var)
  file(RELATIVE_PATH _rel "${FW_ROOT}" "${src_file}")
  if(_rel MATCHES "^tests/storage/src/test_ra8_io_")
    set(_mod "ra8_tests_storage_io")
  elseif(_rel MATCHES "^tests/storage/src/test_ra8_fs")
    set(_mod "ra8_tests_storage_fs")
  elseif(_rel MATCHES "^tests/([^/]+)/src/")
    set(_mod "ra8_tests_${CMAKE_MATCH_1}")
  elseif(_rel MATCHES "^apps/board/stand_alone/([^/]+)/tests/src/")
    set(_mod "ra8_tests_board_${CMAKE_MATCH_1}")
  elseif(_rel MATCHES "^apps/shared_libs/([^/]+)/tests/src/")
    set(_mod "ra8_tests_app_${CMAKE_MATCH_1}")
  elseif(_rel MATCHES "^examples/ek_ra8d2/common/network_provision/")
    set(_mod "ra8_tests_net")
  else()
    set(_mod "ra8_tests_misc")
  endif()
  set(${out_var}
      "${_mod}"
      PARENT_SCOPE
  )
endfunction()

function(ra8_test_record_target_map logical_name actual_target)
  set_property(GLOBAL APPEND PROPERTY RA8_TEST_MAP_KEYS "${logical_name}")
  set_property(GLOBAL PROPERTY "RA8_TEST_MAP_VAL_${logical_name}" "${actual_target}")
endfunction()

function(_ra8_test_zig_object src out_var)
  if(NOT ZIG_EXECUTABLE)
    find_program(ZIG_EXECUTABLE NAMES zig REQUIRED)
  endif()
  _ra8_zig_cache_dirs(_global_cache _local_cache)
  get_filename_component(_stem "${src}" NAME_WE)
  get_filename_component(_src_dir "${src}" DIRECTORY)
  file(GLOB _src_deps CONFIGURE_DEPENDS "${_src_dir}/*.zig")
  string(SHA256 _src_hash "${src}")
  string(SUBSTRING "${_src_hash}" 0 8 _src_tag)
  set(_obj_dir "${CMAKE_BINARY_DIR}/zig_test_objs")
  set(_obj "${_obj_dir}/${_src_tag}_${_stem}.o")
  get_property(_declared GLOBAL PROPERTY "ra8_test_zig_obj_${_src_tag}_${_stem}")
  if(NOT _declared)
    set_property(GLOBAL PROPERTY "ra8_test_zig_obj_${_src_tag}_${_stem}" ON)
    file(MAKE_DIRECTORY "${_obj_dir}")
    add_custom_command(
      OUTPUT "${_obj}"
      COMMAND
        "${CMAKE_COMMAND}" -E env "ZIG_GLOBAL_CACHE_DIR=${_global_cache}" "${ZIG_EXECUTABLE}"
        build-obj -fPIC -O ReleaseSafe -Mroot=${src} --cache-dir "${_local_cache}"
        -femit-bin=${_obj}
      DEPENDS ${_src_deps}
      COMMENT "Compiling host test Zig unit ${_stem}.zig"
      VERBATIM
    )
    set_source_files_properties("${_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
  endif()
  set(${out_var}
      "${_obj}"
      PARENT_SCOPE
  )
endfunction()

function(ra8_test_add_sources name)
  set(_resolved_srcs "")
  foreach(_s IN LISTS ARGN)
    if(_s MATCHES "\.zig$")
      _ra8_test_zig_object("${_s}" _zig_obj)
      list(APPEND _resolved_srcs "${_zig_obj}")
    else()
      list(APPEND _resolved_srcs "${_s}")
    endif()
  endforeach()
  if(TARGET "${name}")
    target_sources("${name}" PRIVATE ${_resolved_srcs})
    return()
  endif()
  get_property(_mod GLOBAL PROPERTY "RA8_TEST_MOD_${name}")
  if(NOT _mod)
    return()
  endif()
  foreach(_s IN LISTS _resolved_srcs)
    set_property(GLOBAL APPEND PROPERTY "RA8_MOD_${_mod}_EXTRA_SRCS" "${_s}")
  endforeach()
endfunction()

function(ra8_test_add_include_dirs name)
  if(TARGET "${name}")
    target_include_directories("${name}" PRIVATE ${ARGN})
    return()
  endif()
  get_property(_mod GLOBAL PROPERTY "RA8_TEST_MOD_${name}")
  if(NOT _mod)
    return()
  endif()
  foreach(_d IN LISTS ARGN)
    set_property(GLOBAL APPEND PROPERTY "RA8_TEST_INCS_${name}" "${_d}")
    set_property(GLOBAL APPEND PROPERTY "RA8_MOD_${_mod}_EXTRA_INCS" "${_d}")
  endforeach()
endfunction()

function(ra8_test_add_compile_defs name)
  if(TARGET "${name}")
    target_compile_definitions("${name}" PRIVATE ${ARGN})
    return()
  endif()
  get_property(_mod GLOBAL PROPERTY "RA8_TEST_MOD_${name}")
  if(NOT _mod)
    return()
  endif()
  foreach(_def IN LISTS ARGN)
    set_property(GLOBAL APPEND PROPERTY "RA8_TEST_DEFS_${name}" "${_def}")
  endforeach()
endfunction()

function(ra8_test_add_link_libs name)
  if(TARGET "${name}")
    target_link_libraries("${name}" PRIVATE ${ARGN})
    return()
  endif()
  get_property(_mod GLOBAL PROPERTY "RA8_TEST_MOD_${name}")
  if(NOT _mod)
    return()
  endif()
  foreach(_lib IN LISTS ARGN)
    set_property(GLOBAL APPEND PROPERTY "RA8_MOD_${_mod}_LINK_LIBS" "${_lib}")
  endforeach()
endfunction()

function(ra8_finalize_test_modules)
  get_property(_modules GLOBAL PROPERTY RA8_TEST_MODULES)
  if(_modules)
    list(REMOVE_DUPLICATES _modules)
    file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/gen")
    foreach(_mod IN LISTS _modules)
      get_property(_tests GLOBAL PROPERTY "RA8_MOD_${_mod}_TESTS")
      get_property(_extra_srcs GLOBAL PROPERTY "RA8_MOD_${_mod}_EXTRA_SRCS")
      get_property(_extra_incs GLOBAL PROPERTY "RA8_MOD_${_mod}_EXTRA_INCS")
      get_property(_link_libs GLOBAL PROPERTY "RA8_MOD_${_mod}_LINK_LIBS")

      if(_extra_srcs)
        list(REMOVE_DUPLICATES _extra_srcs)
      endif()
      if(_extra_incs)
        list(REMOVE_DUPLICATES _extra_incs)
      endif()
      if(_link_libs)
        list(REMOVE_DUPLICATES _link_libs)
      endif()

      set(_decls "")
      set(_entries "")
      set(_test_srcs "")

      foreach(_tname IN LISTS _tests)
        get_property(_tsrc GLOBAL PROPERTY "RA8_TEST_SRC_${_tname}")
        get_property(_tincs GLOBAL PROPERTY "RA8_TEST_INCS_${_tname}")
        get_property(_tdefs GLOBAL PROPERTY "RA8_TEST_DEFS_${_tname}")
        list(APPEND _test_srcs "${_tsrc}")

        set(_defs_prop "main=ra8_test_entry_${_tname}")
        if(_tdefs)
          list(APPEND _defs_prop ${_tdefs})
        endif()
        set_source_files_properties(
          "${_tsrc}" PROPERTIES COMPILE_DEFINITIONS "${_defs_prop}" INCLUDE_DIRECTORIES "${_tincs}"
        )

        string(APPEND _decls "int ra8_test_entry_${_tname}(void);\n")
        string(APPEND _entries "  {\"${_tname}\", ra8_test_entry_${_tname}},\n")
      endforeach()

      foreach(_esrc IN LISTS _extra_srcs)
        if(_esrc MATCHES "\.o$")
          continue()
        endif()
        get_filename_component(_esrc_dir "${_esrc}" DIRECTORY)
        get_filename_component(_esrc_leaf "${_esrc_dir}" NAME)
        get_filename_component(_esrc_unit "${_esrc_dir}" DIRECTORY)
        set(_eincs
            "${RA8_TEST_SHARED_INCLUDE_DIRS};${RA8_UNIT_TEST_COMMON_INCLUDE_DIRS};${_extra_incs}"
        )
        if(_esrc_leaf STREQUAL "src" AND IS_DIRECTORY "${_esrc_unit}/inc")
          list(APPEND _eincs "${_esrc_unit}/inc")
        endif()
        list(REMOVE_DUPLICATES _eincs)
        set_source_files_properties("${_esrc}" PROPERTIES INCLUDE_DIRECTORIES "${_eincs}")
      endforeach()

      set(_gen_main "${CMAKE_CURRENT_BINARY_DIR}/gen/${_mod}_main.c")
      set(RA8_GEN_MOD "${_mod}")
      set(RA8_GEN_DECLS "${_decls}")
      set(RA8_GEN_ENTRIES "${_entries}")
      configure_file("${CMAKE_CURRENT_SOURCE_DIR}/cmake/module_main.c.in" "${_gen_main}" @ONLY)

      add_executable(
        ${_mod} "${_gen_main}" ${_test_srcs} ${_extra_srcs} $<TARGET_OBJECTS:ra8_core_hal>
      )
      target_compile_options(${_mod} PRIVATE -Wall -Wextra -Werror)
      target_compile_definitions(${_mod} PRIVATE RA8_TEST_REPO_ROOT="${FW_ROOT}")
      set_target_properties(${_mod} PROPERTIES LINKER_LANGUAGE CXX)
      target_include_directories(${_mod} PRIVATE ${RA8_UNIT_TEST_COMMON_INCLUDE_DIRS})
      if(REFLOW_USE_LITEHTML)
        target_link_libraries(${_mod} PRIVATE litehtml gumbo)
      endif()
      if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        target_link_options(${_mod} PRIVATE -Wl,--no-relax)
      endif()
      if(_link_libs)
        target_link_libraries(${_mod} PRIVATE ${_link_libs})
      endif()

      foreach(_tname IN LISTS _tests)
        add_test(NAME ${_tname} COMMAND ${_mod} --test ${_tname})
      endforeach()
    endforeach()
  endif()

  get_property(_map_keys GLOBAL PROPERTY RA8_TEST_MAP_KEYS)
  set(_json_lines "{\n")
  if(_map_keys)
    list(REMOVE_DUPLICATES _map_keys)
    list(SORT _map_keys)
    list(LENGTH _map_keys _num_keys)
    set(_idx 0)
    foreach(_k IN LISTS _map_keys)
      math(EXPR _idx "${_idx} + 1")
      get_property(_v GLOBAL PROPERTY "RA8_TEST_MAP_VAL_${_k}")
      if(_idx LESS _num_keys)
        string(APPEND _json_lines "  \"${_k}\": \"${_v}\",\n")
      else()
        string(APPEND _json_lines "  \"${_k}\": \"${_v}\"\n")
      endif()
    endforeach()
  endif()
  string(APPEND _json_lines "}\n")
  find_package(
    Python3
    COMPONENTS Interpreter
    QUIET
  )
  if(Python3_Interpreter_FOUND)
    add_test(NAME test_ra8_shard_tests COMMAND "${Python3_EXECUTABLE}"
                                               "${CMAKE_CURRENT_SOURCE_DIR}/test_shard_tests.py"
    )
  endif()
  file(
    CONFIGURE
    OUTPUT
    "${CMAKE_CURRENT_BINARY_DIR}/test_target_map.json"
    CONTENT
    "${_json_lines}"
    @ONLY
  )
endfunction()
