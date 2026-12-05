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

test.compile(verilator_flags2=['--cc', '--output-split 2000', '--output-split-cfuncs 200'],
             verilator_make_gmake=False)

# A trigger test is emitted as a term for each word of the trigger vector it reads, which must
# count towards the limits, so no function or file has many more terms than its limit. The size
# checked is that of the code emitted, so it is counted in the generated C++.
max_func = 0
max_file = 0
for filename in test.glob_some(test.obj_dir + "/*.cpp"):
    file_terms = 0
    func_terms = 0
    for line in test.file_contents(filename).splitlines():
        if re.match(r'\S.*\) \{$', line):
            func_terms = 0
        terms = len(re.findall(r'Triggered\[\d+U\]', line))
        func_terms += terms
        file_terms += terms
        max_func = max(max_func, func_terms)
    max_file = max(max_file, file_terms)
if max_func > 400:
    test.error("Function with too many trigger terms: " + str(max_func))
if max_file > 3000:
    test.error("File with too many trigger terms: " + str(max_file))

test.passes()
