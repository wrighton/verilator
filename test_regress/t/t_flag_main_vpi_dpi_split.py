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
test.top_filename = "t/t_flag_main_vpi_dpi.v"
test.pli_filename = "t/t_flag_main_vpi_dpi.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi.out"

# The archive given to the link
test.run(cmd=[
    "cd " + test.obj_dir + " && " + os.environ["CXX"] + " -c " + test.t_dir +
    "/t_flag_main_vpi_dpi_lib.cpp -o user_lib.o && ar rcs libuser.a user_lib.o"
])

# As t_flag_main_vpi_dpi, with each function in a file of its own, so in an archive member of its
# own the executable does not otherwise use
test.compile(make_pli=True,
             verilator_flags2=[
                 "--binary --vpi --public-flat-rw --output-split 1",
                 test.t_dir + "/t_flag_main_vpi_dpi_user.cpp",
                 "-LDFLAGS " + os.path.abspath(test.obj_dir + "/libuser.a")
             ])

# Without a linker that takes a dynamic list, a DPI export function in an archive member nothing
# in the executable references is not linked, as documented
if (re.search(r'^CFG_LDFLAGS_DYNAMIC_LIST =',
              test.file_contents(test.root + "/include/verilated.mk"), re.M)
        and not os.path.exists(test.obj_dir + "/" + test.vm_prefix + "__dynamic_exe.list")):
    test.skip("Linker takes no dynamic list")

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

test.passes()
