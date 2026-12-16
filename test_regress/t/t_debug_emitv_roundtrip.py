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

# Verilog output of assignments, read back in place of them: they mean the same

source = test.top_filename
with open(source, 'r', encoding="utf8") as fh:
    original = fh.read()

test.lint(v_flags2=["-Wno-SYMRSVDWORD", "--timing", "--dumpi-tree 9", "--debug-emitv"])


def printed(stage, var):
    filename = test.glob_some(test.obj_dir + "/" + test.vm_prefix + "_*_" + stage + ".tree.v")[0]
    with open(filename, 'r', encoding="utf8") as fh:
        got = re.search(r'^\s*' + var + r' = (.*);$', fh.read(), re.M)
    if not got:
        test.error("No assignment of " + var + " in " + filename)
        return var
    return got.group(1)


# Patterns as written before width, and conversions after, of an assignment's value or cast
rhs = {var: printed("cellsort", var) for var in ('ps', 'e', 'bs', 'ia', 'es')}
rhs.update({var: printed("widthcommit", var) for var in ('ua', 'rv', 'd', 'n', 'np', 'nc', 'nu')})
readback = original
for var, value in rhs.items():
    readback = re.sub(r'^(\s*' + var + r' = ).*;$',
                      lambda m, v=value: m.group(1) + v + ";",
                      readback,
                      count=1,
                      flags=re.M)
test.top_filename = test.obj_dir + "/t_readback.v"
with open(test.top_filename, 'w', encoding="utf8") as fh:
    fh.write(readback)

test.compile(verilator_flags2=["-Wno-SYMRSVDWORD", "--timing"])

test.execute()

test.passes()
