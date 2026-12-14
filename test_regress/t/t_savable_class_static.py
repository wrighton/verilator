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

test.compile(v_flags2=["--savable"], save_time=500)

test.execute(check_finished=False, all_run_flags=['+save_time=500'])

if not os.path.exists(test.obj_dir + "/saved.vltsv"):
    test.error("Saved.vltsv not created")

test.execute(all_run_flags=['+save_restore=1'])

# Every save and restore function a class declares is defined, the class's own type included
cpps = ''.join(test.file_contents(cpp) for cpp in test.glob_some(test.obj_dir + '/*.cpp'))
names = []
for header in test.glob_some(test.obj_dir + '/*.h'):
    name = None
    for line in test.file_contents(header).splitlines():
        m = re.search(r'(?:^|\*/)\s*class\s+(?:alignas\(\w+\)\s+)?(\w+)[^;]*\{', line)
        if m:
            name = m.group(1)
            names.append(name)
        m = re.search(r'void (__Vserialize|__Vdeserialize)\(', line)
        if name and m and name + '::' + m.group(1) + '(' not in cpps:
            test.error("No definition of " + name + "::" + m.group(1))
if not any(name.endswith('Counter') for name in names):
    test.error("No class type Counter made")

test.passes()
