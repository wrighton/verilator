#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import re

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_flag_main_vpi_dpi_lib_create.v"
test.pli_filename = "t/t_flag_main_vpi_dpi_lib_create.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi_lib_create.out"

# As t_flag_main_vpi_dpi_lib_create, with each function of the library in a file of its own, so
# its DPI export in an archive member of its own the executable does not otherwise use
test.vm_prefix = "Vplib"
test.compile(make_main=False,
             verilator_make_gmake=False,
             verilator_flags2=["--protect-lib plib --top-module plib --output-split 1"])
test.run(logfile=test.obj_dir + "/Vplib_make.log",
         cmd=[os.environ["MAKE"], "-C", test.obj_dir, "-f", "Vplib.mk", "libplib.a"])

test.vm_prefix = "Vt"
test.compile(make_pli=True,
             verilator_flags2=[
                 "--binary --vpi --top-module t +define+USE_LIB", test.obj_dir + "/plib.sv",
                 os.path.abspath(test.obj_dir + "/libplib.a")
             ])

# Without a linker that takes a dynamic list, a DPI export function in an archive member nothing
# in the executable references is not linked, as documented
if (re.search(r'^CFG_LDFLAGS_DYNAMIC_LIST =',
              test.file_contents(test.root + "/include/verilated.mk"), re.M)
        and not os.path.exists(test.obj_dir + "/Vt__dynamic_exe.list")):
    test.skip("Linker takes no dynamic list")

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

test.passes()
