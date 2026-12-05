#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2025 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import glob
import re

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = "t/t_flag_main_vpi.v"
test.pli_filename = "t/t_flag_main_vpi.cpp"
test.golden_filename = "t/t_flag_main_vpi.out"

# As t_flag_main_vpi, built with CMake: the executable enables the loader of VPI libraries, and
# exports the functions a VPI library loaded at runtime may call
test.compile(make_pli=True,
             verilator_make_gmake=False,
             verilator_make_cmake=True,
             verilator_flags2=["--main --exe --timing --vpi --public-flat-rw"])

exported = test.run_capture("nm -D --defined-only " + test.obj_dir + "/" + test.vm_prefix)
# Each the type and name of a symbol
symbols = [line.split()[-2:] for line in exported.splitlines() if line.strip()]
names = [name for _, name in symbols]
if "vpi_handle_by_name" not in names:
    test.error("Not exported: vpi_handle_by_name")
# Where the list of the symbols to export was made, as with a linker that takes one, none of the
# model's or the runtime library's own, but unique symbols ('u'), as of static variables of inline
# functions, which gold exports anyway
if glob.glob(test.obj_dir + "/" + test.vm_prefix + "__dynamic_exe*.list"):
    leaked = [
        name for kind, name in symbols
        if kind != 'u' and re.search(r'Verilated|' + test.vm_prefix, name)
    ]
    if leaked:
        test.error("Exported model or runtime library symbols, e.g. " + leaked[0])

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

test.passes()
