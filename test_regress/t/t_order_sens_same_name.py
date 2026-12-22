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

test.compile(verilator_flags2=['--binary'])

# Triggers of equally named signals are in the order of their scopes' names, not of their
# addresses
names = []
for filename in test.glob_some(test.obj_dir + "/" + test.vm_prefix + "___024root*.cpp"):
    for match in re.finditer(r"trigger index \d+ is active: @\(negedge t\.(u_\w)\.rst_n\)",
                             test.file_contents(filename)):
        names.append(match.group(1))
if names != sorted(names) or len(names) != 8:
    test.error("Triggers not in name order: " + " ".join(names))

test.execute()

test.passes()
