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

# A library whose results are reused and the model using it must both be built with -fhier-reuse,
# or both without
OPT = {"with": ["-fhier-reuse"], "without": []}
for name, reuses in (("blk", True), ("my__blk", True), ("blk", False)):
    defines = ["-DTEST_NAME=" + name] + ([] if reuses else ["-DTEST_NO_REUSE"])
    base = f"{test.obj_dir}/{name}_{int(reuses)}"
    for lib, flags in OPT.items():
        test.run(logfile=f"{base}_{lib}.log",
                 cmd=[
                     os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc", "--lib-create", name,
                     "--prefix", "Vblk", "-DTEST_BLK", "-Mdir", f"{base}_{lib}", test.top_filename
                 ] + defines + flags)
        if reuses:
            test.file_grep(f"{base}_{lib}/{name}.sv", r'/\*verilator dpi_cache\*/')
        else:
            test.file_grep_not(f"{base}_{lib}/{name}.sv", r'dpi_cache')
    for lib in OPT:
        for top, flags in OPT.items():
            bad = reuses and lib != top
            logfile = f"{base}_{lib}_{top}.log"
            test.run(
                logfile=logfile,
                fails=bad,
                cmd=[
                    os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc", "--prefix", "Vt",
                    "-Mdir", f"{base}_{lib}_{top}", f"{base}_{lib}/{name}.sv", test.top_filename
                ] + defines + flags)
            if bad:
                test.file_grep(
                    logfile, r"%Error: .*Hierarchical block or library '" + name + "' was built " +
                    lib + r" -fhier-reuse, and this model " + top + r"\n")

test.passes()
