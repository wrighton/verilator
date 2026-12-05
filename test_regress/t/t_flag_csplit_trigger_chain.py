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
test.top_filename = "t/t_flag_csplit_trigger.v"

test.compile(verilator_flags2=['--cc'], verilator_make_gmake=False)

# A trigger test reading many words of the trigger vector must not be emitted as one long chain
# of ORs, as a C++ compiler takes time and memory growing with the square of the depth of a
# chain. The depth is that of the code emitted, so it is measured in the generated C++, as the
# longest run of '|' operators within one pair of parentheses: at most 15, for 16 terms.
max_chain = 0
for filename in test.glob_some(test.obj_dir + "/*.cpp"):
    depth_ors = [0]
    for tok in re.findall(r'\|\||[()|]', test.file_contents(filename)):
        if tok == '(':
            depth_ors.append(0)
        elif tok == ')':
            max_chain = max(max_chain, depth_ors.pop())
            if not depth_ors:
                depth_ors = [0]
        elif tok == '|':
            depth_ors[-1] += 1
if max_chain > 15:
    test.error("Chain of too many ORs: " + str(max_chain))

test.passes()
