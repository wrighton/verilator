#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2024 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt')
# Instances that form a cycle are walked once
test.timeout(30 if not test.have_dev_asan else 60)

test.lint(verilator_flags2=["--error-limit", "100"],
          fails=True,
          expect_filename=test.golden_filename)

test.passes()
