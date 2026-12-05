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

MAX_SIZE_BYTES = 480000

test.compile(verilator_flags2=[
    "--output-split 400", "--output-groups 2", "--output-groups-size",
    str(MAX_SIZE_BYTES)
])

# All the generated headers exceed the size limit, but most are class headers that only the
# files using their classes include
header_bytes = sum(os.path.getsize(f) for f in test.glob_some(test.obj_dir + "/*.h"))
if header_bytes <= MAX_SIZE_BYTES:
    test.error("Headers are only " + str(header_bytes) + " bytes")

# So files are still concatenated
test.file_grep(test.obj_dir + "/" + test.vm_prefix + "_classes.mk", r'vm_classes_')

test.execute()

test.passes()
