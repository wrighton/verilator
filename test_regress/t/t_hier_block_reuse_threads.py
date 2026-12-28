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

test.scenarios('vltmt')

# Each task runs on its thread, whatever it costs
test.compile(verilator_flags2=[
    '--binary', '--hierarchical', '-fhier-reuse', '--stats', '-CFLAGS',
    '-DVL_THREADS_SERIAL_COST=0'
],
             threads=4)

test.file_grep(
    test.obj_dir + "/" + test.vm_prefix + "__hier.dir/" + test.vm_prefix + "__stats.txt",
    r'MTask graph, library instances checked for unordered updates\s+(\d+)', 3)

values = []
for n in range(20):
    log = test.obj_dir + "/run_" + str(n) + ".log"
    test.run(logfile=log, cmd=[test.obj_dir + "/" + test.vm_prefix])
    values.append(re.match(r'(?s).*All Finished', test.file_contents(log)))
    if not values[n] or values[n].group(0) != values[0].group(0):
        test.error("Run " + str(n) + " differs from the first one")

test.passes()
