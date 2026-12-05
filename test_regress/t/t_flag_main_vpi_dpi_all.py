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
import sys

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_flag_main_vpi_dpi.v"
test.pli_filename = "t/t_flag_main_vpi_dpi.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi.out"

# The archive given to the link
test.run(cmd=[
    "cd " + test.obj_dir + " && " + os.environ["CXX"] + " -c " + test.t_dir +
    "/t_flag_main_vpi_dpi_lib.cpp -o user_lib.o && ar rcs libuser.a user_lib.o"
])

# As t_flag_main_vpi_dpi, linked as where the linker takes no list of the symbols to export,
# so the executable exports all its symbols
test.compile(make_pli=True,
             verilator_flags2=[
                 "--binary --vpi --public-flat-rw -MAKEFLAGS CFG_LDFLAGS_DYNAMIC_LIST=",
                 test.t_dir + "/t_flag_main_vpi_dpi_user.cpp",
                 "-LDFLAGS " + os.path.abspath(test.obj_dir + "/libuser.a")
             ])

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

if sys.platform.startswith('linux'):
    exported = test.run_capture("nm -D --defined-only " + test.obj_dir + "/" + test.vm_prefix)
    if not re.search(r'Verilated', exported):
        test.error("Runtime library symbols not exported")

test.passes()
