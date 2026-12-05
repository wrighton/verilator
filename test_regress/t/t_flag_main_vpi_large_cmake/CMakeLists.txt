######################################################################
#
# DESCRIPTION: CMake script for t_flag_main_vpi_large_cmake
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
#
######################################################################

cmake_minimum_required(VERSION 3.19)
project(t_flag_main_vpi_large_cmake CXX)

find_package(verilator REQUIRED)

# A model loading VPI libraries of many files, in a directory of a long path, so that the paths
# of its objects are longer together than a command argument may be
string(REPEAT "d" 200 VDIR_PART)
add_executable(Vt)
verilate(Vt
    PREFIX Vt
    VERILATOR_ARGS --main --exe --timing --vpi -fno-inline --output-split 1
    DIRECTORY "${CMAKE_BINARY_DIR}/${VDIR_PART}/${VDIR_PART}/${VDIR_PART}"
    SOURCES "${TEST_TOP}"
)
