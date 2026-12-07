#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')

DEPTHS = (100, 200, 400)

# A constraint passing a member read through a chain of class handles to a function, and a '?:'
# of a value whose condition reads a member through a class handle, sampled into temporaries
test.top_filename = f"{test.obj_dir}/{test.name}.v"
with open(test.top_filename, "w", encoding="utf8") as fh:
    fh.write("class Item;\n  bit [6:0] v;\nendclass\n")
    for d in DEPTHS:
        fh.write(f"class N{d}_{d};\n  bit [6:0] v;\nendclass\n")
        for i in range(d - 1, -1, -1):
            fh.write(f"class N{d}_{i};\n  N{d}_{i + 1} h;\nendclass\n")
        fh.write(f"class C{d};\n  N{d}_0 o;\n  Item a;\n  rand bit [6:0] x, y, z;\n")
        fh.write("  function bit [6:0] f(bit [6:0] v);\n    return v;\n  endfunction\n")
        fh.write(f"  constraint c {{\n    x == f(o.{'h.' * d}v);\n")
        fh.write("    y == ((a.v > 3) ? z : 7'd2);\n  }\nendclass\n")
    fh.write("module t;\n  initial begin\n")
    for d in DEPTHS:
        fh.write(f"    begin\n      automatic C{d} c = new;\n")
        fh.write("      void'(c.randomize());\n    end\n")
    fh.write("  end\nendmodule\n")

test.compile(verilator_flags2=["--stats"], make_main=False, verilator_make_gmake=False)

# The setup of each constraint emits one cache level per handle of its chain, as the temporaries
# are no handle of a chain, without which it emitted none
test.file_grep(test.stats, r'Randomize, Null check path levels\s+(\d+)', sum(DEPTHS) + len(DEPTHS))

test.passes()
