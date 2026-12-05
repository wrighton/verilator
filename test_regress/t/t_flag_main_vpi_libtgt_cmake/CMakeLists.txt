######################################################################
#
# DESCRIPTION: CMake script for t_flag_main_vpi_libtgt_cmake
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
#
######################################################################

cmake_minimum_required(VERSION 3.19)
project(t_flag_main_vpi_libtgt_cmake CXX)

find_package(verilator REQUIRED)

set(TOP "${CMAKE_CURRENT_SOURCE_DIR}/../t_flag_main_vpi_dpi_lib_create.v")

# The library with a DPI export, made by --protect-lib, a target of this project
add_library(plib STATIC)
verilate(plib
    PREFIX Vplib
    VERILATOR_ARGS --protect-lib plib --top-module plib
    DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/plib"
    SOURCES "${TOP}"
)

# The model loading VPI libraries, linking the library by its target name, and the DPI export
# of the library, which it references
add_executable(Vt "${CMAKE_CURRENT_SOURCE_DIR}/keep.cpp")
target_link_libraries(Vt PRIVATE plib)
verilate(Vt
    PREFIX Vt
    VERILATOR_ARGS --main --exe --timing --vpi --top-module t +define+USE_LIB
    SOURCES "${TOP}" "${CMAKE_CURRENT_BINARY_DIR}/plib/plib.sv"
)
