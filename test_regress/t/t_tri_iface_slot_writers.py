#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('simulator')

test.compile(verilator_flags2=['--binary', '--timing', '--stats'])

test.execute()

# One slot combining each instance of t, H and the top writing one interface instance per path,
# of each strength
test.file_grep(test.stats, r'Tristate, Interface slots combining instances of a module\s+(\d+)', 7)

test.passes()
