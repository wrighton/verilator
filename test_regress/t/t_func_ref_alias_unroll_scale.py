#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# Writes through a ref argument between many bindings of its width, before and in a loop
# that is unrolled, check each binding once, not once for each write

import vltest_bootstrap

test.scenarios('vlt')
test.top_filename = test.obj_dir + "/t_func_ref_alias_unroll_scale.v"

N = 2000


def gen(filename):
    with open(filename, 'w', encoding="utf8") as fh:
        fh.write("module t;\n")
        fh.write("  int cnt;\n")
        fh.write("  int cnt2;\n")
        fh.write("  bit flag;\n")
        fh.write("  class C;\n")
        for i in range(N):
            fh.write("    static bit b%d;\n    static bit c%d;\n" % (i, i))
        for i in range(10):
            fh.write("    static bit d%d;\n" % i)
        fh.write("    static function void f(ref bit r);\n")
        # Bindings before many writes, then bindings after them, read in the loop
        for i in range(N):
            fh.write("      b%d = 1'b1;\n" % i)
        for i in range(N):
            fh.write("      r = 1'b0;\n")
        for i in range(N):
            fh.write("      c%d = 1'b1;\n" % i)
        fh.write("      cnt = 0;\n")
        fh.write("      for (int k = 0; k < 2; k++) begin\n")
        for i in range(N):
            fh.write("        r = c%d;\n" % i)
        fh.write("        cnt = cnt + 1;\n")
        fh.write("      end\n")
        fh.write("    endfunction\n")
        # Without ref arguments, nothing to log, around many inner loops
        fh.write("    static function void noref();\n")
        fh.write("      cnt2 = 0;\n")
        fh.write("      // verilator unroll_full\n")
        fh.write("      for (int k = 0; k < %d; k++) begin\n" % N)
        for i in range(10):
            fh.write("        d%d = 1'b%d;\n" % (i, i % 2))
        fh.write("        for (int j = 0; j < 2; j++) cnt2 = cnt2 + 1;\n")
        fh.write("      end\n")
        fh.write("    endfunction\n")
        fh.write("  endclass\n")
        fh.write("  initial begin\n")
        fh.write("    C::f(flag);\n")
        fh.write("    C::noref();\n")
        fh.write("    if (cnt2 != %d) $stop;\n" % (2 * N))
        fh.write("    if (cnt != 2 || flag != 1'b1 || C::b0 != 1'b1) $stop;\n")
        fh.write('    $write("*-* All Finished *-*\\n");\n')
        fh.write("    $finish;\n")
        fh.write("  end\n")
        fh.write("endmodule\n")


gen(test.top_filename)

test.compile(verilator_flags2=['--binary', '--stats', '--unroll-stmts', '1000000'])

test.file_grep(test.stats, r'Optimizations, Loop unrolling, Unrolled loops\s+(\d+)', N + 2)
checks = int(
    test.file_grep(
        test.stats,
        r'Optimizations, Loop unrolling, Bindings checked for ref argument aliases\s+(\d+)')[0])
if checks > 4 * N:
    test.error("Bindings checked for ref argument aliases " + str(checks) + " > " + str(4 * N))
# Only the bindings of the width of a ref argument written in the loop are logged
logged = int(
    test.file_grep(
        test.stats,
        r'Optimizations, Loop unrolling, Bindings logged for ref argument aliases\s+(\d+)')[0])
if logged > N:
    test.error("Bindings logged for ref argument aliases " + str(logged) + " > " + str(N))

test.execute()

test.passes()
