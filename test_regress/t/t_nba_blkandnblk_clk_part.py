#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

# Not split, so the blocking and nonblocking assignments to 's' stay in the same procedure
test.compile(verilator_flags2=['--binary', '--stats', '-fno-split'])

test.execute()

# 'p' is ordered, as the nonblocking update of bit 2 starts within the blocking write of bits
# 3:0. So is 'u', as the nonblocking update of bit 5 from the initial process overlaps its
# blocking write, though the procedure's own update reaches higher. 's' is not, as the other
# nonblocking update is to a part its blocking assignment does not write.
test.file_grep(test.stats, r'NBA, variables with blocking writes ordered before commit\s+(\d+)', 2)

test.passes()
