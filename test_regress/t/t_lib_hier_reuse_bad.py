#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os

import vltest_bootstrap

test.scenarios('vlt')

# A library and the model using it must both be built with -fhier-reuse, or both without, also if
# its results are not reused, as the option makes the model check the order of its updates
OPT = {"with": ["-fhier-reuse"], "without": []}
# The name of the library, a macro choosing its logic, and with which builds its results are reused
for name, define, reuses in (
    ("blk", "TEST_STATE", ("with", "without")),
    ("my__blk", "TEST_STATE", ("with", "without")),
    ("blk", "TEST_PUBLIC", ("without", )),
    ("blk", "TEST_TIME", ()),
):
    defines = ["-DTEST_NAME=" + name, "-D" + define]
    base = f"{test.obj_dir}/{name}_{define}"
    for lib, flags in OPT.items():
        test.run(logfile=f"{base}_{lib}.log",
                 cmd=[
                     os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc", "--lib-create", name,
                     "--prefix", "Vblk", "-DTEST_BLK", "-Mdir", f"{base}_{lib}", test.top_filename
                 ] + defines + flags)
        wrapper = f"{base}_{lib}/{name}.sv"
        if lib in reuses:
            test.file_grep(wrapper, r'/\*verilator dpi_cache\*/')
        else:
            test.file_grep_not(wrapper, r'dpi_cache')
        if lib == "without":
            test.file_grep_not(wrapper, r'hier_reuse')
    for lib in OPT:
        for top, flags in OPT.items():
            logfile = f"{base}_{lib}_{top}.log"
            test.run(
                logfile=logfile,
                fails=(lib != top),
                cmd=[
                    os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc", "--prefix", "Vt",
                    "-Mdir", f"{base}_{lib}_{top}", f"{base}_{lib}/{name}.sv", test.top_filename
                ] + defines + flags)
            if lib != top:
                test.file_grep(
                    logfile, r"%Error: .*Hierarchical block or library '" + name + "' was built " +
                    lib + r" -fhier-reuse, and this model " + top + r"\n")

test.passes()
