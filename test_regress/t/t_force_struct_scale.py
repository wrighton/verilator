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

# Reading a structure with forced parts costs code proportional to the forced parts, not to its
# size (about 30 KB here, several MB if each read builds each element)
MAX_CPP_BYTES = 200000

test.compile(timing_loop=True, verilator_flags2=["--timing", "--stats"])

test.execute()

cpp_bytes = int(test.file_grep(test.stats, r'Output, C\+\+ bytes written\s+(\d+)')[0])
if cpp_bytes > MAX_CPP_BYTES:
    test.error(f"Wrote {cpp_bytes} bytes of C++ (over {MAX_CPP_BYTES})")

test.passes()
