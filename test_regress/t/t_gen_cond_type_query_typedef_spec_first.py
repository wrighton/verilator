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

test.scenarios('simulator')
test.top_filename = "t/t_gen_cond_type_query_typedef_spec.v"

test.compile(verilator_flags2=["+define+T_OTHER_FIRST", "--debug-check", "--dump-tree"])

test.execute()

# The types the queries read in place, in the type table after V3Param, refer to those of the
# specialization of the instance each read through, not of the other one
if test.vlt_all:

    def type_table(pattern):
        with open(test.glob_one(test.obj_dir + pattern), encoding="utf8") as fh:
            return fh.read().split("TYPETABLE", 1)[1]

    param_table = type_table("/V*_param.tree")
    width_table = type_table("/V*_width.tree")
    for name, width in (("q_t", "7"), ("r_t", "9")):
        refs = re.findall(r"REFDTYPE (0x[0-9a-f]+) [^\n]*? " + name + r" refdt=", param_table)
        widths = [
            w for ref in refs
            for w in re.findall(ref + r" [^\n]*? " + name + r" refdt=\S+\(w(\d+)\)", width_table)
        ]
        if not refs or widths != [width] * len(refs):
            test.error(name + " in the type table: " + str(refs) + " widths " + str(widths) +
                       ", expected " + width)

test.passes()
