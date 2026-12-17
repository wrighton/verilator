#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('linter')
test.top_filename = "t/t_func_upward_static_unsup.v"

# Reported also with unsupported constructs black boxed
test.lint(verilator_flags2=['--bbox-unsup'],
          fails=True,
          expect_filename="t/t_func_upward_static_unsup.out")

test.passes()
