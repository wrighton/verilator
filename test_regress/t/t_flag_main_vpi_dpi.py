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

# The archive given to the link
test.run(cmd=[
    "cd " + test.obj_dir + " && " + os.environ["CXX"] + " -c " + test.t_dir +
    "/t_flag_main_vpi_dpi_lib.cpp -o user_lib.o && ar rcs libuser.a user_lib.o"
])

# A VPI library loaded at runtime that calls VPI, svdpi and DPI export functions of the model,
# and functions of an --exe source and of an archive given to the link
test.compile(make_pli=True,
             verilator_flags2=[
                 "--binary --vpi --public-flat-rw", test.t_dir + "/t_flag_main_vpi_dpi_user.cpp",
                 "-LDFLAGS " + os.path.abspath(test.obj_dir + "/libuser.a")
             ])

test.execute(all_run_flags=["+verilator+vpi+" + test.obj_dir + "/libvpi.so"],
             check_finished=True,
             expect_filename=test.golden_filename)

# With a linker that takes a list of the symbols to export, the executable exports those a VPI
# library may use, and none of the model's or the runtime library's own, except unique
# objects (nm type 'u') some linkers export regardless.  A Verilator without the list, which
# does not set CFG_LDFLAGS_DYNAMIC_LIST, is checked too.
setting = re.search(r'^CFG_LDFLAGS_DYNAMIC_LIST = *(.*)$',
                    test.file_contents(test.root + "/include/verilated.mk"), re.M)
if not setting or setting.group(1):
    exported = test.run_capture("nm -D --defined-only " + test.obj_dir + "/" + test.vm_prefix)
    symbols = [line.split()[-2:] for line in exported.splitlines() if len(line.split()) >= 2]
    names = [name for _, name in symbols]
    for name in ("dpix_add", "svSetScope", "vpi_get_value", "Vtb_helper", "user_lib_fn"):
        if name not in names:
            test.error("Not exported: " + name)
    leaked = [
        name for kind, name in symbols
        if kind != 'u' and re.search(r'Verilated|' + test.vm_prefix, name)
    ]
    if leaked:
        test.error("Exported model or runtime library symbols, e.g. " + leaked[0])

test.passes()
