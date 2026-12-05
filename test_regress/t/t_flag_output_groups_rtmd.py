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
test.top_filename = "t/t_flag_output_groups_max_size_class.v"

MAX_SIZE_BYTES = 480000

# Run time model descriptors keep class packages in the symbol table, so every file includes all
# the class headers
test.compile(verilator_flags2=[
    "--rtmd", "--output-split 400", "--output-groups 2", "--output-groups-size",
    str(MAX_SIZE_BYTES)
])

# So no files are concatenated, which is reported
test.file_grep_not(test.obj_dir + "/" + test.vm_prefix + "_classes.mk", r'vm_classes_')
test.file_grep(test.compile_log_filename, r"-Info: --output-groups-size '480000' is not above")

test.execute()

test.passes()
