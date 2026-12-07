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

test.compile(verilator_make_gmake=False, verilator_flags2=['--stats'])

# Of each soft constraint reading the size, only the 'disable soft's of a variable it reads: that
# of 'a' for the first, none for the second, that of 'e' before it for the third
test.file_grep(test.stats, r'Randomize, Disable soft matches examined\s+(\d+)', 2)
# The variables of each soft constraint once: the size and 'a', the size and 'b', the size and 'e'
test.file_grep(test.stats, r'Randomize, Soft constraint variables collected\s+(\d+)', 6)

test.passes()
