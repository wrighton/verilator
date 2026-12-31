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

# A chain of classes, each extending the next, deeper than the C++ compiler's include depth limit
# of 200, named so the most derived sorts first, and its base implementing two interface classes
# that extend one
depth = 400
test.top_filename = f"{test.obj_dir}/in.v"
with open(test.top_filename, "w", encoding="utf8") as f:
    f.write("interface class IBase;\n  pure virtual function int base();\nendclass\n")
    f.write("interface class ILeft extends IBase;\nendclass\n")
    f.write("interface class IRight extends IBase;\nendclass\n")
    f.write(f"class K{depth:04d} implements ILeft, IRight;\n")
    f.write("  virtual function int base();\n    return 7;\n  endfunction\n")
    f.write("  virtual function int level();\n    return 0;\n  endfunction\nendclass\n")
    for k in range(depth - 1, -1, -1):
        f.write(f"class K{k:04d} extends K{k + 1:04d};\n")
        f.write(f"  virtual function int level();\n    return {depth - k};\n  endfunction\n")
        f.write("endclass\n")
    f.write("module t;\n  initial begin\n    automatic K0000 k = new;\n")
    f.write("    automatic IRight r = k;\n")
    f.write(f"    if (k.level() != {depth}) $stop;\n    if (r.base() != 7) $stop;\n")
    f.write("    $write(\"*-* All Finished *-*\\n\");\n    $finish;\n  end\nendmodule\n")

test.compile(verilator_flags2=['--binary'])

test.execute()

test.passes()
