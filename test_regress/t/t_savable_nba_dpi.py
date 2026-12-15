#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap

test.scenarios('vlt_all')

test.compile(make_main=False, verilator_flags2=['--savable', '--exe', test.pli_filename])

test.execute()

# A warning for each save with an update pending, none for the one with none
warnings = re.findall(r'%Warning: Saving model (.*)', test.file_contents(test.run_log_filename))
expected = [
    "'TOP' to " + test.obj_dir + '/' + name +
    ' does not save its 1 nonblocking update(s) pending since the last evaluation'
    for name in ('pending.vltsv', 'pending_again.vltsv')
]
if warnings != expected:
    test.error("Expected warnings " + str(expected) + ", got " + str(warnings))

test.passes()
