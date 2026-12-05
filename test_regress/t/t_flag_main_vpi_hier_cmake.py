#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import re

import vltest_bootstrap

test.scenarios('vlt')
test.pli_filename = "t/t_flag_main_vpi_dpi_lib_create.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi_lib_create.out"

# Built with CMake, which runs verilate() again for the top of a hierarchical model
test.compile(make_pli=True,
             verilator_make_gmake=False,
             verilator_make_cmake=True,
             verilator_flags2=["--main --exe --timing --vpi --hierarchical"])

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

exported = test.run_capture("nm -D --defined-only " + test.obj_dir + "/" + test.vm_prefix)
if not re.search(r' px$', exported, re.M):
    test.error("Not exported: px")

test.passes()
