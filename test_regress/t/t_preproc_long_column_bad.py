#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

import json
import vltest_bootstrap

test.scenarios('vlt')

if test.have_dev_gcov:
    test.skip("Too slow with code coverage")

test.top_filename = f"{test.obj_dir}/in.v"

# Largest column a diagnostic reports; columns past it are reported as it
column_max = (1 << 24) - 1


def pad(width):
    # Whitespace broken by null items, as one long token is slow to lex
    return (" " * 7999 + ";") * (width // 8000) + " " * (width % 8000)


# SARIF (kind, file, first message line, line, start column, end column) of each location
dup_text = "Duplicate declaration of module: 't'"
expected = [("related", "in.v", dup_text, 1, column_max, column_max)]
with open(test.top_filename, "w", encoding="utf8") as f:
    # A module name starting at the maximum and ending past it, declared again below
    f.write(pad(column_max - 8) + "module t;\n")
    # A message on a short line after a long one
    f.write('  $warning("reset");\n')
    expected.append(("primary", "in.v", "reset", 2, 3, 11))
    # A message one column past the maximum, two alike messages past it which are both
    # reported, a redeclaration, and a missing newline at the end of the file, all past it
    f.write(
        pad(column_max) +
        '$warning("zero"); $warning("same"); $warning("same"); endmodule module t; endmodule')
    past = ["zero", "same", "same", dup_text, "Missing newline at end of file (POSIX 3.206)."]
    expected += [("primary", "in.v", text, 3, column_max, column_max) for text in past]

test.timeout(60 if not test.have_dev_asan else 180)

test.lint(fails=True,
          verilator_flags2=['--diagnostics-sarif -Wwarn-EOFNEWLINE'],
          expect_filename=test.golden_filename)

got = []
with open(test.obj_dir + "/" + test.vm_prefix + ".sarif", encoding="utf8") as f:
    for result in json.load(f)["runs"][0]["results"]:
        text = result["message"]["text"].split("\n")[0]
        locations = [("primary", location) for location in result.get("locations", [])]
        if text == dup_text:
            locations += [("related", location) for location in result["relatedLocations"]]
        for kind, location in locations:
            physical = location["physicalLocation"]
            region = physical["region"]
            got.append((kind, os.path.basename(physical["artifactLocation"]["uri"]), text,
                        region["startLine"], region["startColumn"], region["endColumn"]))
if sorted(got) != sorted(expected):
    test.error(f"SARIF locations differ; got {sorted(got)}, expected {sorted(expected)}")

test.passes()
