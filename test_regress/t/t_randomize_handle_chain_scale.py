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

# The longest chains overflow the stack of a compiler built with sanitizers, or of the debug
# compiler, in the recursion of passes before randomization, also without this fix: those
# check the shorter chains only
if (test.have_dev_asan or test.tsan
        or re.search(r'--debug(\s|$)', ' '.join(test.driver_verilator_flags))
        or os.environ.get('VERILATOR_BIN', '').endswith('_dbg')):
    DEPTHS = (64, 128, 256)
else:
    DEPTHS = (64, 128, 256, 512, 1024, 2048)

# Chains of rand class handles, a constraint of the first class reading the last class's member
# through all of them, and the last class constraining it too. Only the first class, the one
# randomized, clones that constraint, not each class on the chain, and its setup reads each
# handle of the path once.
test.top_filename = f"{test.obj_dir}/t_randomize_handle_chain_scale.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    for d in DEPTHS:
        fh.write(f"class C{d}_{d};\n  rand bit [3:0] x;\n  constraint c {{x > 4'd3;}}\nendclass\n")
        for i in range(d - 1, -1, -1):
            fh.write(f"class C{d}_{i};\n  rand C{d}_{i + 1} h;\n")
            if i == 0:
                fh.write(f"  constraint r {{{'h.' * d}x < 4'd9;}}\n")
            fh.write("endclass\n")
    fh.write("module t;\n  initial begin\n")
    for d in DEPTHS:
        fh.write(f"    begin\n      automatic C{d}_0 c = new;\n")
        fh.write("      if (c.randomize() == 0) $stop;\n    end\n")
    fh.write("  end\nendmodule\n")

test.compile(verilator_flags2=["--stats"], make_main=False, verilator_make_gmake=False)

# One clone for each chain, into its first class. Cloning into every class on a chain, each with
# a path of its own, and checking each handle of a path by reading the path to it, was cubic in
# the length of the chain.
test.file_grep(test.stats, r'Randomize, Member object constraints cloned\s+(\d+)', len(DEPTHS))
# Each handle of a chain read once by the setup of the first class's constraint, and once by
# that of the clone
test.file_grep(test.stats, r'Randomize, Null check path levels\s+(\d+)', 2 * sum(DEPTHS))
# One checked run of the statements reading the path, in each of those two setups, whatever
# the length of the path
test.file_grep(test.stats, r'Randomize, Null checked constraint runs\s+(\d+)', 2 * len(DEPTHS))
# Each prefix of a path is found by walking its selects once, a constant number of times
test.file_grep(test.stats, r'Randomize, Null check path steps\s+(\d+)', 12 * sum(DEPTHS))
# Only the read of the member at the end of each path is named, not each select of a handle on
# it while the selects below it are lowered, which held a clone of each prefix at once
test.file_grep(test.stats, r'Randomize, Null read name nodes cloned\s+(\d+)',
               2 * (sum(DEPTHS) + len(DEPTHS)))

# The code is linear in the lengths of the chains too: 4 to 7 KB per handle here, against 30 MB
# for the chain of 64 alone when cubic, and about 130 MB for the chain of 512 when quadratic
cpp_bytes = sum(
    os.path.getsize(os.path.join(test.obj_dir, name)) for name in os.listdir(test.obj_dir)
    if name.endswith(".cpp"))
if cpp_bytes > 12000 * sum(DEPTHS):
    test.error(f"C++ of {cpp_bytes} bytes is not linear in the chain lengths")

test.passes()
