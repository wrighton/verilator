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
test.top_filename = test.obj_dir + "/" + test.name + ".v"

SIZE_SMALL = 100
SIZE_LARGE = 400
PURE = "pure virtual function int f();\nendclass\n"


# A chain of classes C<i>, each extending the one before it and overriding its virtual function,
# called through a handle of the first class, so the call may call the function of any class
def gen_chain(n):
    decls = [
        "class C0;\n  static int s;\n  virtual function void f();\n    s = s + 1;\n"
        "  endfunction\nendclass\n"
    ]
    for i in range(1, n):
        decls.append(f"class C{i} extends C{i - 1};\n  virtual function void f();\n"
                     f"    s = s + {i};\n  endfunction\nendclass\n")
    items = f"  C0 c;\n  C{n - 1} d = new;\n  initial c = d;\n  always @(posedge clk) c.f();\n"
    return decls, items


# A chain of classes O<i> as above, an object of each held by a handle of the first class, each
# called through its handle
def gen_objects(n):
    decls = [
        "class O0;\n  int v;\n  virtual function void f(int x);\n    v = x;\n"
        "  endfunction\nendclass\n"
    ]
    for i in range(1, n):
        decls.append(f"class O{i} extends O{i - 1};\n  virtual function void f(int x);\n"
                     f"    v = x + {i};\n  endfunction\nendclass\n")
    items = f"  O0 objs[{n}];\n  initial begin\n"
    for i in range(n):
        items += f"    begin\n      automatic O{i} o = new;\n      objs[{i}] = o;\n    end\n"
    items += "  end\n"
    for i in range(n):
        items += f"  always @(posedge clk) objs[{i}].f({i});\n"
    return decls, items


# Interface classes in a chain of diamonds, each P<i> extended by A<i> and B<i>, both extended by
# P<i + 1>, implemented by Z, called through P0, so each function is reached by two paths
def gen_diamonds(n):
    decls = ["interface class P0;\n  " + PURE]
    for i in range(n):
        decls.append(f"interface class A{i} extends P{i};\n  " + PURE)
        decls.append(f"interface class B{i} extends P{i};\n  " + PURE)
        decls.append(f"interface class P{i + 1} extends A{i}, B{i};\n  " + PURE)
    decls.append(f"class Z implements P{n};\n  virtual function int f();\n    return 5;\n"
                 "  endfunction\nendclass\n")
    items = "  Z z = new;\n  P0 p;\n  initial begin\n    p = z;\n"
    items += "    if (p.f() != 5) $stop;\n  end\n"
    return decls, items


# A class F, whose function is overridden by each of the classes G<i> extending it, called
# through it
def gen_fan(n):
    decls = [
        "class F;\n  static int s;\n  virtual function void f();\n    s = s + 1;\n"
        "  endfunction\nendclass\n"
    ]
    for i in range(n):
        decls.append(f"class G{i} extends F;\n  virtual function void f();\n"
                     f"    s = s + {i};\n  endfunction\nendclass\n")
    items = f"  F b;\n  G{n - 1} g = new;\n  initial b = g;\n  always @(posedge clk) b.f();\n"
    return decls, items


# Interface classes R<j> each called through, all extended by J, extended by each D<i>, each
# implemented by every S<k>, so the calls through each R<j> reach the same functions
def gen_dense(n):
    decls = [f"interface class R{j};\n  " + PURE for j in range(4 * n)]
    decls.append("interface class J extends " + ", ".join(f"R{j}"
                                                          for j in range(4 * n)) + ";\n  " + PURE)
    decls += [f"interface class D{i} extends J;\n  " + PURE for i in range(n)]
    for k in range(n):
        decls.append(f"class S{k} implements " + ", ".join(f"D{i}" for i in range(n)) +
                     f";\n  virtual function int f();\n    return {k};\n  endfunction\nendclass\n")
    items = "  S0 s = new;\n" + "".join(f"  R{j} r{j};\n" for j in range(4 * n))
    items += "  initial begin\n"
    items += "".join(f"    r{j} = s;\n    if (r{j}.f() != 0) $stop;\n" for j in range(4 * n))
    items += "  end\n"
    return decls, items


# Interface classes J1 and J2 each extending A and B, extended by K, implemented by Z, called
# through A and B
def gen_order(_):
    decls = ["interface class A;\n  " + PURE, "interface class B;\n  " + PURE]
    decls.append("interface class J1 extends A, B;\n  " + PURE)
    decls.append("interface class J2 extends A, B;\n  " + PURE)
    decls.append("interface class K extends J1, J2;\n  " + PURE)
    decls.append("class Z implements K;\n  virtual function int f();\n    return 5;\n"
                 "  endfunction\nendclass\n")
    items = "  Z z = new;\n  A a;\n  B b;\n  initial begin\n    a = z;\n    b = z;\n"
    items += "    if (a.f() != 5) $stop;\n    if (b.f() != 5) $stop;\n  end\n"
    return decls, items


# Compile the shapes of the given size into one design
def compile_shapes(gens, n, flags):
    decls = []
    items = ""
    for gen in gens:
        gen_decls, gen_items = gen(n)
        decls += gen_decls
        items += gen_items
    with open(test.top_filename, 'w', encoding="utf8") as fh:
        fh.write(f"// Generated by {test.name}.py\n")
        fh.write("".join(decls))
        fh.write("module t (\n    input clk\n);\n" + items + "endmodule\n")
    test.compile(verilator_flags2=flags, make_main=False, verilator_make_gmake=False)
    test.file_cache_clear()


# The overriding functions listed for the calls the NBA analysis looks at, and inspected listing
# them
def count(gens, n):
    compile_shapes(gens, n, ["--stats"])
    listed = test.file_grep(test.stats, r'NBA, overriding functions listed for calls\s+(\d+)')
    inspected = test.file_grep(test.stats,
                               r'NBA, overriding functions inspected for calls\s+(\d+)')
    return int(listed[0]), int(inspected[0])


# Each function once, so in linear time as the classes grow: the call through the first class of
# a chain lists each other class once; the calls through the first class of a chain of objects
# share one list; a chain of diamonds lists three functions for each diamond, inspecting four,
# each function reached by two paths walked once; and a call through a fan lists each class once
for size in (SIZE_SMALL, SIZE_LARGE):
    expected = {
        "chain": (size - 1, size - 1),
        "objects": (size - 1, size - 1),
        "diamonds": (3 * size + 1, 4 * size + 1),
        "fan": (size, size)
    }
    counts = count((gen_chain, gen_objects, gen_diamonds, gen_fan), size)
    total = tuple(sum(c[i] for c in expected.values()) for i in range(2))
    if counts != total:
        test.error(f"Listed and inspected {counts} for {size} classes of each shape, expected"
                   f" {total}, as {expected}")

# Calls through different functions reaching the same functions walk them once, using the list
# of the function where the walks meet, so the overriding functions inspected stay in proportion
# to the overrides plus the functions listed for the calls, as the classes grow
ratios = []
for size in (16, 64):
    listed, inspected = count((gen_dense, ), size)
    ratios.append(inspected / (4 * size + size + size * size + listed))
if max(ratios) > 1.2 or ratios[1] > 1.05 * ratios[0]:
    test.error(f"Inspected per override and function listed {ratios} for 16 and 64 classes")

# Each function once, depth first, in the order the classes extend
compile_shapes((gen_order, ), 0, ["--debug --debugi 0 --debugi-V3CallTargets 9"])
for base in ("A", "B"):
    test.file_grep(
        test.compile_log_filename, r"Calls of '__VnoInFunc_f' may call that of \$unit::" + base +
        r" \$unit::J1 \$unit::K \$unit::Z \$unit::J2$")

test.passes()
