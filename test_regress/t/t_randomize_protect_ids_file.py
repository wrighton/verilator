#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import vltest_bootstrap
from xml.etree import ElementTree

test.scenarios('vlt')

if not test.have_solver:
    test.skip("No constraint solver installed")

test.compile(verilator_flags2=["--protect-ids", "--protect-key SECRET_KEY"])

test.execute()

# The file name is protected only as itself, so that its protected name maps back to it
id_map = ElementTree.parse(test.obj_dir + '/' + test.vm_prefix + '__idmap.xml')
files = {entry.get('to') for entry in id_map.getroot() if test.name in entry.get('to')}
if files != {"t/" + test.name + ".v"}:
    test.error("File name protected as " + str(sorted(files)))

test.passes()
