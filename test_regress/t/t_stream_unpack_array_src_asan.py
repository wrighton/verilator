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
test.top_filename = 't/t_stream_unpack_array_src.v'

# AddressSanitizer reports any write outside an array, such as of a slice at a position read from
# the array after one of its elements is written
if not test.have_dev_asan:
    test.skip("No AddressSanitizer, needs a build configured with --enable-dev-asan")
if test.tsan:
    test.skip("ThreadSanitizer not compatible with AddressSanitizer\n")

test.compile(
    verilator_flags2=["--binary", "-CFLAGS -fsanitize=address -LDFLAGS -fsanitize=address"])

test.execute()

test.passes()
