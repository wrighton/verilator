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

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_flag_main_vpi_dpi_lib_create.v"
test.pli_filename = "t/t_flag_main_vpi_dpi_lib_create.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi_lib_create.out"

# As t_flag_main_vpi_libpath_cmake, the library split, so that its DPI export is in an archive
# member nothing in the executable references
test.vm_prefix = "Vplib"
test.compile(make_main=False,
             verilator_make_gmake=False,
             verilator_flags2=["--protect-lib plib --top-module plib --output-split 1"])
test.run(logfile=test.obj_dir + "/Vplib_make.log",
         cmd=[os.environ["MAKE"], "-C", test.obj_dir, "-f", "Vplib.mk", "libplib.a"])

test.vm_prefix = "V" + test.name
test.compile(make_pli=True,
             verilator_make_gmake=False,
             verilator_make_cmake=True,
             verilator_flags2=[
                 "--main --exe --timing --vpi --top-module t +define+USE_LIB",
                 test.obj_dir + "/plib.sv",
                 os.path.abspath(test.obj_dir + "/libplib.a")
             ])

# Where no list of the symbols to export is made, as without a linker that takes one, such a DPI
# export function is not linked, as documented
if not glob.glob(test.obj_dir + "/" + test.vm_prefix + "__dynamic_exe*.list"):
    test.skip("Linker takes no dynamic list")

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

test.passes()
