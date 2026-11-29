#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import glob
import os
import re

import vltest_bootstrap

test.scenarios('vlt')

# Linear growth of the generated identifiers gives 4x from N_SMALL to N_LARGE, names growing
# with the nesting depth of a guard's operators give 16x
N_SMALL = 15
N_LARGE = 60
MAX_RATIO = 6


def identifier_bytes(n):
    # A constraint guard over the members of n class handles, each read checked for null
    test.top_filename = f"{test.obj_dir}/t_{n}.v"
    handles = " ".join(f"rand O h{i};" for i in range(n))
    cond = " && ".join(f"h{i}.en" for i in range(n))
    news = " ".join(f"h{i} = new;" for i in range(n))
    with open(test.top_filename, "w", encoding="utf8") as f:
        f.write("class O;\n  bit en;\nendclass\n")
        f.write(f"class H;\n  {handles}\n  rand bit [3:0] k;\n")
        f.write(f"  constraint c {{ if ({cond}) k == 1; else k == 2; }}\n")
        f.write(f"  function new();\n    {news}\n  endfunction\nendclass\n")
        f.write("module t;\n  H h = new;\n  initial void'(h.randomize());\nendmodule\n")
    for filename in glob.glob(f"{test.obj_dir}/{test.vm_prefix}*"):
        os.remove(filename)
    test.compile(make_main=False, verilator_make_gmake=False)
    total = 0
    longest = 0
    for filename in glob.glob(f"{test.obj_dir}/{test.vm_prefix}*.[ch]*"):
        with open(filename, 'r', encoding="utf8") as fh:
            for name in re.findall(r'__V\w*', fh.read()):
                total += len(name)
                longest = max(longest, len(name))
    return total, longest


small, small_longest = identifier_bytes(N_SMALL)
large, large_longest = identifier_bytes(N_LARGE)
if large > small * MAX_RATIO:
    test.error("Generated identifier bytes scaled superlinearly with the guard: " +
               f"{small} bytes for {N_SMALL} handles, {large} bytes for {N_LARGE} handles " +
               f"(over {MAX_RATIO}x)")
if large_longest > small_longest * 2:
    test.error("Longest generated identifier grew with the guard: " +
               f"{small_longest} characters for {N_SMALL} handles, " +
               f"{large_longest} characters for {N_LARGE} handles")

test.passes()
