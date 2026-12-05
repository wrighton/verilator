#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2025 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import glob
import os
import re

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_flag_main_vpi_dpi_lib_create.v"
test.pli_filename = "t/t_flag_main_vpi_dpi_lib_create.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi_lib_create.out"

# The library, with a DPI export
test.vm_prefix = "Vplib"
test.compile(make_main=False,
             verilator_make_gmake=False,
             verilator_flags2=["--protect-lib plib --top-module plib"])
test.run(logfile=test.obj_dir + "/Vplib_make.log",
         cmd=[os.environ["MAKE"], "-C", test.obj_dir, "-f", "Vplib.mk", "libplib.a"])

# As t_flag_main_vpi_dpi_lib_create, the model built with CMake, which names the executable
test.vm_prefix = "V" + test.name
test.compile(make_pli=True,
             verilator_make_gmake=False,
             verilator_make_cmake=True,
             verilator_flags2=[
                 "--main --exe --timing --vpi --top-module t +define+USE_LIB",
                 test.obj_dir + "/plib.sv",
                 os.path.abspath(test.obj_dir + "/libplib.a")
             ])

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

# The executable exports the library's DPI export, and, where the list of the symbols to export
# was made, as with a linker that takes one, none of the library's model symbols
exported = test.run_capture("nm -D --defined-only " + test.obj_dir + "/" + test.vm_prefix)
if not re.search(r' px$', exported, re.M):
    test.error("Not exported: px")
if glob.glob(test.obj_dir + "/" + test.vm_prefix + "__dynamic_exe*.list"):
    leaked = [line for line in exported.splitlines() if re.search(r' [^u] .*Vplib', line)]
    if leaked:
        test.error("Exported symbols of the library's model, e.g. " + leaked[0])

test.passes()
