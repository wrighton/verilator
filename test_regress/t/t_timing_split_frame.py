#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# The automatic variables of calls inlined into a large coroutine, which outlining splits, are
# passed to the functions it makes in one frame, rather than each by reference. In a module,
# and in a class, whose package declares the frame.

import vltest_bootstrap

test.scenarios('vlt')

test.top_filename = f"{test.obj_dir}/t_timing_split_frame.v"

INPUTS = 17


def ring(f, tasks, delay):
    # Each task calls the next twice, the last the first; 'delay' makes call_0 a coroutine
    for i in range(tasks):
        f.write(f"  task automatic call_{i}(input int n, output int r);\n")
        f.write("    int r1, r2;\n    r = n;\n    if (n > 0) begin\n")
        f.write(f"      call_{(i + 1) % tasks}(n - 1, r1);\n")
        f.write(f"      call_{(i + 1) % tasks}(n - 2, r2);\n")
        f.write("      r = r1 + r2 + 1;\n    end\n")
        if delay and i == 0:
            f.write("    #1;\n")
        f.write("  endtask\n")


with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("package p;\n")
    ring(f, 9, False)
    f.write("endpackage\n")
    f.write("class C;\n  task run(input int n, output int r);\n")
    f.write("    int r1, r2;\n    r = n;\n    if (n > 0) begin\n")
    f.write("      p::call_1(n - 1, r1);\n      p::call_1(n - 2, r2);\n")
    f.write("      r = r1 + r2 + 1;\n    end\n    #1;\n  endtask\nendclass\n")
    f.write("module t;\n")
    ring(f, 10, True)
    # Expected result: r(n) = r(n - 1) + r(n - 2) + 1 for n > 0, else n
    f.write("  function automatic int f(int n);\n    int a, b, c;\n")
    f.write("    if (n <= 0) return n;\n    a = -1;\n    b = 0;\n")
    f.write("    for (int k = 1; k <= n; ++k) begin\n")
    f.write("      c = b + a + 1;\n      a = b;\n      b = c;\n    end\n")
    f.write("    return b;\n  endfunction\n")
    f.write("  initial begin\n    C c;\n    int r;\n    c = new;\n")
    for n in range(INPUTS):
        f.write(f"    call_0({n}, r);\n    if (r != f({n})) $stop;\n")
        f.write(f"    c.run({n}, r);\n    if (r != f({n})) $stop;\n")
    f.write('    $write("*-* All Finished *-*\\n");\n    $finish;\n  end\nendmodule\n')

test.timeout(180)

test.compile(verilator_flags2=['--binary', '--timing', '--stats'])

test.execute()

test.file_grep(test.stats, r'Outline, frames made\s+(\d+)', 20 + 10)
test.file_grep(test.stats, r'Outline, variables moved into frames\s+(\d+)', 5112 + 2554)
# Functions made take frames instead of the variables
test.file_grep(f"{test.obj_dir}/{test.vm_prefix}___024root.h",
               r'__outline0\(\w+ &__Vframe0(, \w+ &__Vframe\d+)*\);')
test.file_grep(f"{test.obj_dir}/{test.vm_prefix}___024unit__03A__03AC__Vclpkg.h",
               r'__outline0\(.* \w+ &__Vframe\d+\);')

test.passes()
