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

# With a limit below the size of a trigger test, each function split off holds one test, which
# must not be inlined back into its caller as if it were small
test.compile(verilator_flags2=['--cc', '--output-split 2000', '--output-split-cfuncs 100'],
             verilator_make_gmake=False)

# The size checked is that of the code emitted, so it is counted in the generated C++
max_func = 0
for filename in test.glob_some(test.obj_dir + "/*.cpp"):
    func_terms = 0
    for line in test.file_contents(filename).splitlines():
        if re.match(r'\S.*\) \{$', line):
            func_terms = 0
        func_terms += len(re.findall(r'Triggered\[\d+U\]', line))
        max_func = max(max_func, func_terms)
if max_func > 250:
    test.error("Function with too many trigger terms: " + str(max_func))

test.passes()
