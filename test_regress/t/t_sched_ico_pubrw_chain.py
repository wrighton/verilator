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

if test.have_dev_gcov:
    test.skip("Too slow with code coverage")

N_SMALL = 2500
N_LARGE = N_SMALL * 4
# Linear scaling gives 4x, quadratic gives 16x; allow for timer noise and machine load
MAX_RATIO = 10
# Ignore the ratio when creating the 'ico' region is fast enough that timer noise dominates
MIN_SECONDS = 1.0


def ico_seconds(n):
    # A chain of public combinational variables: their change detection must not make the
    # triggers of each link include those of all links before it
    test.top_filename = f"{test.obj_dir}/t_{n}.v"
    with open(test.top_filename, "w", encoding="utf8") as fh:
        fh.write("module t (input logic [63:0] i, output logic [63:0] o);\n")
        for k in range(n):
            fh.write(f"  logic [63:0] w{k} /*verilator public_flat_rw*/;\n")
        fh.write("  assign w0 = i;\n")
        for k in range(1, n):
            fh.write(f"  assign w{k} = (w{k - 1} << 1) ^ (w{k - 1} >> 3) ^ i;\n")
        fh.write(f"  assign o = w{n - 1};\n")
        fh.write("endmodule\n")
    test.compile(verilator_flags2=['--vpi', '--stats', '-fico-public-change-detect', '-fno-dfg'],
                 make_main=False,
                 verilator_make_gmake=False)
    # Read anew, as test.file_contents() keeps the contents of the first compile
    with open(test.stats, 'r', encoding="utf8") as fh:
        stats = fh.read()
    shared = re.search(
        r"Scheduling, 'ico' public variables written by 'ico' logic, sharing a trigger\s+(\d+)",
        stats)
    if not shared or int(shared.group(1)) != n:
        test.error(f"Expected {n} public variables sharing a trigger in " + test.stats)
    times = re.findall(r'Stage, Elapsed time \(sec\), \d+_sched-create-ico\s+(\S+)', stats)
    if not times:
        test.error("No 'ico' creation time in " + test.stats)
        return 0.0
    return float(times[0])


small = ico_seconds(N_SMALL)
large = ico_seconds(N_LARGE)
if large > MIN_SECONDS and large > MAX_RATIO * small:
    test.error(f"Creating the 'ico' region scales superlinearly: {small}s for {N_SMALL} links, "
               f"{large}s for {N_LARGE}")

test.passes()
