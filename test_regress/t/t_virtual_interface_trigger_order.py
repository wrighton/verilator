#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import re

import vltest_bootstrap

test.scenarios('vlt_all')

test.compile(verilator_flags2=['--binary'])

# The value-change triggers of the members written through virtual interfaces follow the order
# of the writes, grouped by interface in the order each is first written, whatever the memory
# layout: the order of the variables they compare against, as declared. Their names hold the
# instance and member names, unless protected
if '--protect-ids' not in os.environ.get('VERILATOR_TEST_FLAGS', ''):
    expected = [('ub', 'yy'), ('ub', 'bb'), ('ua', 'zz'), ('ua', 'mm'), ('ua', 'aa'), ('uc', 'xx'),
                ('uc', 'cc')]
    found = []
    for filename in test.glob_some(test.obj_dir + "/" + test.vm_prefix + "___024root.h"):
        with open(filename, 'r', encoding="utf8") as fh:
            for match in re.finditer(
                    r'__Vtrigprevvif_act_\w*?_(u[abc])__(?:__PVT__)?([a-z]{2})(?!\w)', fh.read()):
                if match.groups() not in found:
                    found.append(match.groups())
    if found != expected:
        test.error("Trigger order " + str(found) + ", expected " + str(expected))

test.execute()

test.passes()
