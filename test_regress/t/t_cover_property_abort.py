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

test.compile(verilator_flags2=['--binary', '--timing', '--assert', '--coverage-user'])

test.execute(all_run_flags=["+verilator+coverage+file+" + test.obj_dir + "/coverage.dat"])

# A cover without a pass statement counts as one with it
counts = dict(
    re.findall(r"\x01o\x02(\w+)\x01.*' (\d+)$", test.file_contents(test.coverage_filename), re.M))
for name, count in counts.items():
    if name.endswith('_q') and counts.get(name[:-2]) != count:
        test.error(f"Cover {name} counted {count}, {name[:-2]} {counts.get(name[:-2])}")
expects = dict(re.findall(r'^COVEXP (\w+) (\d+)$', test.file_contents(test.run_log_filename),
                          re.M))
if len(expects) != 1:
    test.error("Missing COVEXP lines")
for name, count in expects.items():
    if counts.get(name) != count:
        test.error(f"Cover {name} counted {counts.get(name)}, expected {count}")

test.passes()
