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
test.pli_filename = "t/" + test.name + ".cpp"

test.compile(verilator_flags2=['--binary', '--stats', test.pli_filename])

test.execute()

# The waits on elements of dynamic arrays and queues, sizes of queues, bits of wide values and
# elements of fixed arrays of any size, nested selects and those of a variable of the module
# included, skip evaluating their triggers while those keep their values, except those on bits of
# wide elements of queues and dynamic arrays
test.file_grep(test.stats,
               r'Timing, event controls skipping unchanged trigger evaluations\s+(\d+)', 13)
test.file_grep(test.stats,
               r'Timing, elements, bits and sizes read again to skip evaluations\s+(\d+)', 15)
# The wait on an element of a fixed array, with a tracked index, waits for it to change instead
test.file_grep(test.stats, r'Timing, event controls evaluated on value changes\s+(\d+)', 1)

test.passes()
