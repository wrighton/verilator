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

if test.have_dev_gcov:
    test.skip("Too slow with code coverage")

test.top_filename = f"{test.obj_dir}/in.v"

# Two branches on one line, past the largest column a diagnostic reports
column_max = (1 << 24) - 1
with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("module t;\n")
    # Whitespace broken by null items, as one long token is slow to lex
    width = column_max + 50
    f.write((" " * 7999 + ";") * (width // 8000) + " " * (width % 8000) + "initial begin"
            " if ($test$plusargs(\"take_first\")) $display(\"first\");"
            " else $display(\"not first\");"
            " if ($test$plusargs(\"take_second\")) $display(\"second\");"
            " else $display(\"not second\");"
            " $finish; end\n")
    f.write("endmodule\n")

test.timeout(60 if not test.have_dev_asan else 180)

test.compile(verilator_flags2=['--coverage-branch'])

test.execute(all_run_flags=['+take_first'])

test.run(cmd=[
    os.environ["VERILATOR_ROOT"] + "/bin/verilator_coverage",
    "--write",
    test.obj_dir + "/merged.dat",
    test.obj_dir + "/coverage.dat",
],
         verilator_run=True)

# Each arm of each branch keeps its own point, in source order: the first branch takes its
# if arm, the second its else arm
points = []
with open(test.obj_dir + "/merged.dat", encoding="utf8") as f:
    for record in re.findall(r"^C '(.*)' (\d+)$", f.read(), re.MULTILINE):
        keys = dict(key.split("\x02") for key in record[0].split("\x01")[1:])
        points.append((int(keys["n"]), keys["o"], int(record[1])))
arms = [(arm, count) for _, arm, count in sorted(points)]
columns = {column for column, _, _ in points}
if len(columns) != 4 or arms != [("if", 1), ("else", 0), ("if", 0), ("else", 1)]:
    test.error(f"Unexpected branch coverage points: {sorted(points)}")

test.passes()
