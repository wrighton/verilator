#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2025 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import glob

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_flag_main_vpi_dpi_hier.v"
test.pli_filename = "t/t_flag_main_vpi_dpi_hier.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi_hier.out"

# As t_flag_main_vpi_dpi_hier_split, built with CMake
test.compile(make_pli=True,
             verilator_make_gmake=False,
             verilator_make_cmake=True,
             verilator_flags2=["--main --exe --timing --vpi --hierarchical --output-split 1"])

# Where no list of the symbols to export is made, as without a linker that takes one, a DPI export
# function in an archive member nothing in the executable references is not linked, as documented
if not glob.glob(test.obj_dir + "/" + test.vm_prefix + "__dynamic_exe*.list"):
    test.skip("Linker takes no dynamic list")

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

test.passes()
