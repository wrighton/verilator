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

test.compile(verilator_flags2=['--hierarchical --binary --build-jobs 2'],
             make_main=False,
             verilator_make_gmake=False)

# Only one make, once the hierarchical block is built, may build in the top module's directory,
# as each also builds the block, so two at the same time would write the same files
test.file_grep_count(test.compile_log_filename,
                     r"make\[\d+\]: Entering directory [`']\S*/" + test.name + r"'", 1)

test.execute()

test.passes()
