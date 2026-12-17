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

test.timeout(120)

test.compile(verilator_flags2=['--hierarchical', '--timing', '--stats'])

test.file_grep(f"{test.obj_dir}/Vsub_eguard_deep/Vsub_eguard_deep__stats.txt",
               r'Scheduling, library combo eval guard enabled\s+(\d+)', 1)

test.execute()

test.passes()
