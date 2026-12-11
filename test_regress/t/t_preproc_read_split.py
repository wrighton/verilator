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

test.top_filename = f"{test.obj_dir}/{test.name}.v"

# Source lines crossing 64 KiB boundaries of the file: their text in messages and in
# matching control file contents must be unchanged
BOUNDARY = 64 * 1024
text = ["`define M 1\n"]


def size():
    return sum(len(s) for s in text)


def pad_to(offset):
    # Comment lines until the next line starts at 'offset'
    remaining = offset - size()
    while remaining > 0:
        fill = min(remaining, 100)
        text.append("//" + "p" * (fill - 3) + "\n" if fill >= 3 else "\n" * fill)
        remaining -= fill


def place(line, split):
    # Add 'line' so that its character at index 'split' starts the next boundary
    pad_to((size() // BOUNDARY + 1) * BOUNDARY - split)
    text.append(line)


# Redefinitions warned about with their source text: split inside the line, between its CR
# and LF, and starting at a boundary
place("`define M 2  // Split in the line\n", 5)
line = "`define M 3  // Split in the line end\r\n"
place(line, line.index("\n"))
place("`define M 4  // Starts the read\n", 0)
text.append("module t;\n")
# Boundary inside text matched by the control file contents, waiving the warning on 'wd'
place("  // NEEDLE_IN_CONTENTS\n", 11)
text.append("  wire [7:0] wd = 4'hd;\n")
# Boundary between the CR and the LF of a line in the control file contents, which keeps
# its CR so does not waive the warning on 'we'
line = "  // CR_IN_CONTENTS\r\n"
place(line, line.index("\n"))
text.append("  wire [7:0] we = 4'he;\n")
# Boundary just before the newline ending a line in the control file contents, waiving the
# warning on 'wf'
line = "  // NL_IN_CONTENTS\n"
place(line, line.index("\n"))
text.append("  wire [7:0] wf = 4'hf;\n")
text.append("  wire [7:0] wg = 4'h9;\n")
text.append("endmodule\n")
# Text matched by the control file contents in a final line without a newline, waiving the
# warning on 'wg'
text.append("// TAIL_IN_CONTENTS")

with open(test.top_filename, "w", encoding="latin-1", newline="") as f:
    f.write("".join(text))

test.lint(fails=True, v_flags2=[test.vlt_filename], expect_filename=test.golden_filename)

test.passes()
