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

# The module header includes the class headers declaring the struct types it holds, so every file
# includes them, and they exceed the size limit
class_bytes = sum(
    os.path.getsize(f) for f in test.glob_some(test.obj_dir + "/*__03A__03A*__Vclpkg.h"))
if class_bytes <= MAX_SIZE_BYTES:
    test.error("Class headers are only " + str(class_bytes) + " bytes")

# So no files are concatenated, which is reported
test.file_grep_not(test.obj_dir + "/" + test.vm_prefix + "_classes.mk", r'vm_classes_')
test.file_grep(test.compile_log_filename, r"-Info: --output-groups-size '480000' is not above")

test.execute()

test.passes()
