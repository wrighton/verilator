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

test.compile(make_main=False, verilator_flags2=['--savable', '--exe', test.pli_filename])

test.execute()

# One warning, for the save with an assignment pending, not for the one with none
warnings = re.findall(r'%Warning: Saving to (\S+) drops (\d+) nonblocking assignment',
                      test.file_contents(test.run_log_filename))
if warnings != [(test.obj_dir + '/pending.vltsv', '1')]:
    test.error("Expected one warning, for pending.vltsv, got " + str(warnings))

test.passes()
