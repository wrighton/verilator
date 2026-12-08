#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import os
import re

import vltest_bootstrap

test.scenarios('vlt_all')

# So that all the files compared are of these compiles
test.clean_objs()


# Move the files of the model of the last compile to dirname, without the node addresses of
# their decorations, which differ between compiles; return their names
def move_model(dirname):
    os.makedirs(dirname)
    for filename in test.glob_some(test.obj_dir + "/" + test.vm_prefix + "*.[ch]*"):
        with open(filename, encoding="utf8") as fh:
            text = re.sub(r' 0x[0-9a-f]+\*/', '*/', fh.read())
        with open(dirname + "/" + os.path.basename(filename), "w", encoding="utf8") as fh:
            fh.write(text)
        os.remove(filename)
    return sorted(os.listdir(dirname))


# The model without the covers
test.compile(verilator_flags2=['--no-assert', '--timing', '-DNO_COVERS'],
             verilator_make_gmake=False)
without_files = move_model(test.obj_dir + "/without")

# Under --no-assert, the covers with pass statements add nothing to it
test.compile(verilator_flags2=['--no-assert', '--timing'], verilator_make_gmake=False)
with_files = move_model(test.obj_dir + "/with")

if with_files != without_files:
    test.error("Covers under --no-assert change the files of the model")
for basename in with_files:
    test.files_identical(test.obj_dir + "/with/" + basename, test.obj_dir + "/without/" + basename)

test.passes()
