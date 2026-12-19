#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# The drivers through the two ports, which may name one interface instance, keep a contribution
# slot each, counted by --stats

import vltest_bootstrap

test.scenarios('vlt')

# Lint only: a build of a top module with interface ports stops with "Unsupported: Interfaced
# port on top level module", as it does before this change
test.lint(verilator_flags2=["--stats"])

test.file_grep(test.stats, r'Tristate, External interface rank pairs\s+(\d+)', 2)

test.passes()
