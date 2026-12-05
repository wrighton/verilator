#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import glob
import os
import re

import vltest_bootstrap

# If a test fails, broken .cmake may disturb the next run
test.clean_objs()

test.scenarios('vlt')
test.top_filename = "t/t_flag_main_vpi_dpi_lib_create.v"
test.pli_filename = "t/t_flag_main_vpi_dpi_lib_create.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi_lib_create.out"

if not test.have_cmake:
    test.skip("Test requires CMake; ignore error since not available or version too old")

# As t_flag_main_vpi_libpath_cmake, the library a target of the same CMake project, which the
# executable links by its name
test.run(logfile=test.obj_dir + "/cmake.log",
         cmd=[
             'cd "' + test.obj_dir + '" && cmake ' + test.t_dir + '/' + test.name,
             "-DCMAKE_PREFIX_PATH=" + os.environ["VERILATOR_ROOT"]
         ])
test.run(logfile=test.obj_dir + "/build.log",
         cmd=['cd "' + test.obj_dir + '" && cmake --build . -j ' + str(test.max_procs)])

test.run(logfile=test.obj_dir + "/pli_compile.log",
         cmd=[os.environ['CXX'], *test.pli_flags, "-DIS_VPI", test.pli_filename])

# Where no list of the symbols to export is made, as without a linker that takes one, the DPI
# export function, which nothing in the executable references, is not linked, as documented
if not glob.glob(test.obj_dir + "/**/Vt__dynamic_exe*.list", recursive=True):
    test.skip("Linker takes no dynamic list")

test.execute(executable=test.obj_dir + "/Vt",
             all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

# The executable exports the library's DPI export, and none of the library's model symbols
exported = test.run_capture("nm -D --defined-only " + test.obj_dir + "/Vt")
if not re.search(r' px$', exported, re.M):
    test.error("Not exported: px")
leaked = [line for line in exported.splitlines() if re.search(r' [^u] .*Vplib', line)]
if leaked:
    test.error("Exported symbols of the library's model, e.g. " + leaked[0])

test.passes()
