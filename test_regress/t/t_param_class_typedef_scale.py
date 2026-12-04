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

# A specialized class with many members of a typedef of a specialization of another class, after
# many declarations: in a package, in a module, and in a class. Naming the scope of the class for
# each member by walking back through the declarations before it, or rescanning the scope for its
# parameters, would make V3Param take most of the verilation time.
N = 16000
RUNS = 3
# V3Param takes about 10% of the verilation time for each, else 75% to 85%
MAX_SHARE = 0.3


def gen_body(fh, indent):
    fh.write(f"{indent}class Base #(int W = 1);\n")
    fh.write(f"{indent}  bit [W-1:0] x;\n")
    fh.write(f"{indent}endclass\n")
    for i in range(N):
        fh.write(f"{indent}typedef bit d{i}_t;\n")
    fh.write(f"{indent}class C #(int W = 1);\n")
    fh.write(f"{indent}  typedef Base#(W) b_t;\n")
    for i in range(N):
        fh.write(f"{indent}  b_t m{i};\n")
    fh.write(f"{indent}endclass\n")


def gen_package(fh):
    fh.write("package p;\n")
    gen_body(fh, "  ")
    fh.write("endpackage\n")
    fh.write("module t;\n")
    fh.write("  p::C #(2) c;\n")
    fh.write("endmodule\n")


def gen_module(fh):
    fh.write("module t;\n")
    gen_body(fh, "  ")
    fh.write("  C #(2) c;\n")
    fh.write("endmodule\n")


def gen_class(fh):
    fh.write("package p;\n")
    fh.write("  class Outer;\n")
    gen_body(fh, "    ")
    fh.write("  endclass\n")
    fh.write("endpackage\n")
    fh.write("module t;\n")
    fh.write("  p::Outer::C #(2) c;\n")
    fh.write("endmodule\n")


def param_share(gen):
    test.top_filename = test.obj_dir + "/" + test.name + "_" + gen.__name__ + ".v"
    with open(test.top_filename, 'w', encoding="utf8") as fh:
        gen(fh)
    best = None
    # Best of several runs, so other load on the machine does not make it fail
    for _ in range(RUNS):
        test.lint(verilator_flags2=["--stats", "--no-debug-check"])
        with open(test.stats, 'r', encoding="utf8") as fh:
            stats = fh.read()
        param = re.search(r'Stage, Elapsed time \(sec\), \d+_param\s+([0-9.]+)', stats)
        total = re.search(r'Stage, Elapsed time \(sec\), TOTAL\s+([0-9.]+)', stats)
        share = float(param.group(1)) / float(total.group(1))
        best = share if best is None else min(best, share)
    return best


for gen in (gen_package, gen_module, gen_class):
    share = param_share(gen)
    if share > MAX_SHARE:
        test.error(f"{gen.__name__}: V3Param took {share:.0%} of verilation time, expected at"
                   f" most {MAX_SHARE:.0%}")

test.passes()
