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

test.compile(verilator_flags2=['--stats'])

test.file_grep(test.stats, r'CUse, Implementation includes\s+(\d+)', 13)
test.file_grep(test.stats, r'CUse, Interface class forward declarations\s+(\d+)', 6)
test.file_grep(test.stats, r'CUse, Interface includes\s+(\d+)', 1)

# Headers of classes forward declare the classes they use, and only include their base class
prefix = test.obj_dir + "/" + test.vm_prefix + "___024unit__03A__03A"
test.file_grep(prefix + "Derived.h", r'#include "[^"]*__03ABase\.h"')
test.file_grep_count(prefix + "Derived.h", r'#include "V', 1)
test.file_grep(prefix + "Derived.h", r'class [^ ]*__03AParam;')
test.file_grep_not(prefix + "User.h", r'#include "V')

test.execute()

test.passes()
