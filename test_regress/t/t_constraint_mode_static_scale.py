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

D_SMALL = 32
D_LARGE = D_SMALL * 4
# Linear growth gives 4x; a copy of the mask on each call, of a word at depth 32 and of 4 at 128,
# gives 8x; repeating the classes above gives 16x
MAX_RATIO = 6


def generated_count(shape, depth, pattern):
    # A chain of classes declaring static constraints with a mode, and constraint_mode() of all
    # the constraints of an object of the last class through a handle of the root class
    # - 'root': each class replaces a constraint of the root, so the setters can repeat the
    #   classes above them
    # - 'names': each class replaces a constraint of the class above it, so the mask of the
    #   replaced names declared below grows with the depth, and passing it can copy it
    prefix = f"Vt_{shape}_{depth}"
    test.top_filename = f"{test.obj_dir}/{prefix}.v"
    with open(test.top_filename, "w", encoding="utf8") as f:
        f.write("class C0;\n  rand bit [14:0] x;\n")
        f.write("  static constraint s0 {x != 15'd1;}\n")
        f.write("  static constraint t0 {x != 15'd2;}\n")
        f.write("endclass\n")
        for d in range(1, depth):
            replaced = "s0" if shape == 'root' else f"s{d - 1}"
            f.write(f"class C{d} extends C{d - 1};\n")
            f.write(f"  static constraint {replaced} {{x != 15'd{d + 1000};}}\n")
            f.write(f"  static constraint s{d} {{x != 15'd{d + 2000};}}\n")
            f.write(f"  static constraint t{d} {{x != 15'd{d + 3000};}}\n")
            f.write("endclass\n")
        f.write("module t;\n  initial begin\n")
        f.write(f"    automatic C{depth - 1} leaf = new;\n")
        f.write("    automatic C0 root = leaf;\n")
        f.write("    root.constraint_mode(0);\n")
        f.write("    $finish;\n  end\nendmodule\n")
    test.compile(vm_prefix=prefix, make_main=False, verilator_make_gmake=False)
    count = 0
    for filename in test.glob_some(f"{test.obj_dir}/{prefix}*.cpp"):
        with open(filename, 'r', encoding="utf8") as fh:
            count += len(re.findall(pattern, fh.read()))
    return count


def check_growth(shape, what, pattern):
    small = generated_count(shape, D_SMALL, pattern)
    large = generated_count(shape, D_LARGE, pattern)
    if small == 0 or large == 0 or large > small * MAX_RATIO:
        test.error(f"Shape '{shape}': {what} grow from {small} at depth {D_SMALL} to {large} at"
                   f" depth {D_LARGE}: none, or over {MAX_RATIO}x")


# Writes of the static modes
check_growth('root', "static mode writes", r'__Vstaticconstraintmode\.atWrite\(')
# Uses of the mask of replaced names, including any copy of it
check_growth('names', "mask uses", r'seen')

test.passes()
