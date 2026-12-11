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

test.lint(verilator_flags2=['-Wwarn-ARRAYWITH'], fails=True, expect_filename=test.golden_filename)

test.extract(in_filename=test.top_filename,
             out_filename=test.root + "/docs/gen/ex_ARRAYWITH_faulty.rst",
             lines="7-12")

# Lint the excerpt alone, so the message lines up with its line numbers
test.mkdir_ok(test.obj_dir + "/t")
with open(test.top_filename, 'r', encoding="utf8") as fh:
    excerpt = fh.readlines()[6:12]
with open(test.obj_dir + "/t/example.v", 'w', encoding="utf8") as fh:
    fh.writelines(excerpt)
root = os.path.abspath(os.environ["VERILATOR_ROOT"])  # The command runs in obj_dir
test.run(logfile=test.obj_dir + "/example.log",
         cmd=[
             "cd", test.obj_dir, "&&", "VERILATOR_ROOT=" + root, "perl", root + "/bin/verilator",
             "--lint-only", "-Wwarn-ARRAYWITH", "t/example.v"
         ],
         fails=True,
         verilator_run=True)

test.extract(in_filename=test.obj_dir + "/example.log",
             out_filename=test.root + "/docs/gen/ex_ARRAYWITH_msg.rst",
             lineno_adjust=0,
             lines="1-6")

test.passes()
