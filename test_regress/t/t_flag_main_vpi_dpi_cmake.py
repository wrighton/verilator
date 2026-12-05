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
test.top_filename = "t/t_flag_main_vpi_dpi.v"
test.pli_filename = "t/t_flag_main_vpi_dpi.cpp"
test.golden_filename = "t/t_flag_main_vpi_dpi.out"

# The archive given to the link
test.run(cmd=[
    "cd " + test.obj_dir + " && " + os.environ["CXX"] + " -c " + test.t_dir +
    "/t_flag_main_vpi_dpi_lib.cpp -o user_lib.o && ar rcs libuser.a user_lib.o"
])

# As t_flag_main_vpi_dpi, built with CMake
test.compile(make_pli=True,
             verilator_make_gmake=False,
             verilator_make_cmake=True,
             verilator_flags2=[
                 "--main --exe --timing --vpi --public-flat-rw",
                 test.t_dir + "/t_flag_main_vpi_dpi_user.cpp",
                 "-LDFLAGS " + os.path.abspath(test.obj_dir + "/libuser.a")
             ])

exported = test.run_capture("nm -D --defined-only " + test.obj_dir + "/" + test.vm_prefix)
symbols = [line.split()[-2:] for line in exported.splitlines() if len(line.split()) >= 2]
names = [name for _, name in symbols]
for name in ("dpix_add", "svSetScope", "vpi_get_value"):
    if name not in names:
        test.error("Not exported: " + name)
# Where the list of the symbols to export was made, as with a linker that takes one, also the
# functions of an --exe source and of an archive given to the link, and none of the model's or the
# runtime library's own, but unique objects (nm type 'u') some linkers export regardless
if glob.glob(test.obj_dir + "/" + test.vm_prefix + "__dynamic_exe*.list"):
    for name in ("Vtb_helper", "user_lib_fn"):
        if name not in names:
            test.error("Not exported: " + name)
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
