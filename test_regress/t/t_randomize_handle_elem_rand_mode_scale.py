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

if not test.have_solver:
    test.skip("No constraint solver installed")

DEPTHS = (4, 8, 12)

# Arrays of objects each holding two rand handles to an object of the next class, and so on to a
# depth, so of many paths of handles to the last class, an element of each array with rand_mode
# off: the objects its object holds keep their values, whatever the depth
test.top_filename = f"{test.obj_dir}/t_randomize_handle_elem_rand_mode_scale.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    for d in DEPTHS:
        fh.write(f"class L{d}_{d};\n  rand bit [7:0] v;\nendclass\n")
        for k in range(d - 1, -1, -1):
            fh.write(f"class L{d}_{k};\n  rand bit [7:0] v;\n")
            fh.write(f"  rand L{d}_{k + 1} x;\n  rand L{d}_{k + 1} y;\n")
            fh.write("  function new();\n    x = new;\n    y = new;\n  endfunction\nendclass\n")
        fh.write(f"class H{d};\n  rand L{d}_0 r[3];\n")
        fh.write("  constraint c {foreach (r[i]) r[i].x.v > 8'd3;}\n")
        fh.write("  function new();\n    foreach (r[i]) r[i] = new;\n  endfunction\nendclass\n")
    fh.write("module t;\n  initial begin\n")
    for d in DEPTHS:
        fh.write(f"    begin\n      automatic H{d} h = new;\n      h.r[2].x.v = 8'd5;\n")
        fh.write("      h.r[2].rand_mode(0);\n")
        fh.write("      repeat (5) begin\n        if (h.randomize() == 0) $stop;\n")
        fh.write("        if (h.r[2].x.v != 8'd5 || h.r[1].x.v <= 8'd3) $stop;\n      end\n")
        fh.write("    end\n")
    fh.write('    $write("*-* All Finished *-*\\n");\n    $finish;\n  end\nendmodule\n')

test.compile(verilator_flags2=["--stats"])

test.execute()

# The code keeping the values of the objects an element with rand_mode off holds is the same
# whatever the depth: a few calls for each array, against one for each field on each path, two
# for each class at each depth more, before
pins = 0
for name in os.listdir(test.obj_dir):
    if name.endswith(".cpp"):
        with open(os.path.join(test.obj_dir, name), "r", encoding="utf8") as fh:
            pins += len(re.findall(r'\bpin_frozen(_prefix)?\(', fh.read()))
if pins > 8 * len(DEPTHS):
    test.error(f"{pins} pins of elements with rand_mode off, not bounded by the arrays")

test.passes()
