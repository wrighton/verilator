#!/usr/bin/env python3
# DESCRIPTION: Verilator: Verilog Test driver/expect definition
#
# This program is free software; you can redistribute it and/or modify it
# under the terms of either the GNU Lesser General Public License Version 3
# or the Perl Artistic License Version 2.0.
# SPDX-FileCopyrightText: 2026 Wilson Snyder
# SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

# Whether the combinational update of the wrapper of a library may reuse its results, and why not

import vltest_bootstrap

test.scenarios('vlt')

CASES = (
    # Assertions and what they report do not affect the outputs, nor random clocked state
    ("reused", None, """
  assign o = a + 8'd1;
  always_comb if (a == 8'hff) $display("[%0t] saturated", $time);
  always_comb assert #0 (a != 8'hfe) else $error("bad at %0t", $time);
  assert property (@(posedge clk) a != 8'hfd);
  int rnd;
  always_ff @(posedge clk) rnd <= $random;
"""),
    # Nor what logic affecting them reports
    ("reported", None, """
  logic [7:0] w;
  function automatic logic [7:0] add1(input logic [7:0] v);
    /*verilator no_inline_task*/
    return v + 8'd1;
  endfunction
  always_comb begin
    if (a == 8'hff) begin
      w = 8'd0;
      $display("[%0t] saturated", $time);
    end else if (a == 8'hfe) begin
      w = 8'd1;
      $stop;
    end else if (a == 8'hfd) begin
      w = 8'd2;
      $finish;
    end else begin
      w = add1(a);
    end
  end
  assign o = w;
"""),
    # Reading a public variable, logic runs at every evaluation
    ("every_eval", "logic run at every evaluation with effects", """
  logic [7:0] st = 0;
  logic [7:0] pr  /*verilator public_flat_rw*/ = 8'd3;
  always @(posedge clk) st <= st + a;
  assign o = st ^ a;
  always_comb begin
    if (pr[0]) $display("[%0t] blk eval a=%0d", $time, a);
    assert (pr != 8'd3 || a != 8'd5) else $error("a is 5 at %0t", $time);
  end
"""),
    # Nor if it reads a file, outside the outputs' logic
    ("every_eval_file", "logic run at every evaluation with effects", """
  int observe  /*verilator public_flat_rw*/ = 1;
  int fd, last_byte;
  initial fd = $fopen("letters.txt", "r");
  assign o = a + 8'd1;
  always_comb begin
    if (observe != 0 && fd != 0) last_byte = $fgetc(fd);
    else last_byte = -1;
  end
  final $display("LAST=%0d", last_byte);
"""),
    # Nor if it calls a function having one
    ("every_eval_call", "logic run at every evaluation with effects", """
  logic [7:0] pr  /*verilator public_flat_rw*/ = 8'd3;
  logic [7:0] seen;
  function automatic logic [7:0] report(input logic [7:0] v);
    /*verilator no_inline_task*/
    $display("[%0t] v=%0d", $time, v);
    return v;
  endfunction
  assign o = a;
  always_comb seen = report(pr);
"""),
    # Nor if it triggers an event, which wakes logic without a change of value
    ("every_eval_event", "logic run at every evaluation with effects", """
  logic [7:0] pr  /*verilator public_flat_rw*/ = 8'd3;
  event ev;
  int cnt = 0;
  assign o = a;
  // verilator lint_off LATCH
  always_comb if (pr[0]) -> ev;
  // verilator lint_on LATCH
  always @(ev) cnt++;
  final $display("CNT=%0d", cnt);
"""),
    # Also if it keeps a value from its previous evaluation, as a reused call has the inputs of
    # the previous one and nothing clocked since
    ("every_eval_state", None, """
  // verilator lint_off LATCH
  // verilator lint_off UNOPTFLAT
  logic [7:0] cnt = 8'd0;
  always @* if (a[0]) cnt = cnt + 8'd1;
  // verilator lint_on UNOPTFLAT
  // verilator lint_on LATCH
  assign o = a + cnt;
""", "", ["-fno-ico-change-detect"]),
    # Nor if logic affecting the outputs reads anything the evaluation does not see change: the
    # state of a class object, which its methods change unseen
    ("class_member", "calls a method of a class object", """
  class Acc;
    logic [7:0] v = 0;
    function void add(logic [7:0] d); v = v + d; endfunction
    function logic [7:0] get(); return v; endfunction
  endclass
  Acc acc = new;
  always_ff @(posedge clk) acc.add(a);
  assign o = acc.get();
"""),
    # A variable C++ code may write
    ("cpp_public", "reads a variable C code may write", """
  // verilator lint_off UNOPTPUBLIC
  logic [7:0] pc  /*verilator public*/  /*verilator public_flat_rw*/ = 8'd5;
  // verilator lint_on UNOPTPUBLIC
  assign o = a + pc;
"""),
    # Logic only the clocks wake may read anything, as only the clock updates, which are not
    # reused, run it: a foreign function
    ("dpi_import", None, """
  import "DPI-C" function int dpi_add(input int v);
  logic [7:0] st = 0;
  always_ff @(posedge clk) st <= 8'(dpi_add(int'(a)));
  assign o = st;
"""),
    # A random number, or the time
    ("random_clocked", None, """
  logic [7:0] st = 0;
  always_ff @(posedge clk) st <= a ^ 8'($random);
  assign o = st;
"""),
    ("time_clocked", None, """
  logic [7:0] st = 0;
  always_ff @(posedge clk) st <= a ^ 8'($time);
  assign o = st;
"""),
    # Nor through a class object, by any handle
    ("every_eval_object", "reads a variable of a type not named", """
  class C;
    int cnt;
  endclass
  logic [7:0] pr  /*verilator public_flat_rw*/ = 8'd3;
  C c = new;
  C c2;
  int snap;
  always_comb begin
    c2 = c;
    c2.cnt = c2.cnt + int'(pr);
    snap = c2.cnt;
  end
  assign o = a + 8'(snap);
"""),
    # But it may write a temporary before reading it
    ("every_eval_temp", None, """
  logic [7:0] pr  /*verilator public_flat_rw*/ = 8'd3;
  logic [7:0] t, u;
  always_comb begin
    t = a ^ pr;
    u = t + 8'd1;
  end
  assign o = u;
""", "", ["--vpi", "-fvpi-write-invalidation"]),
    # Without that option C++ code may write such a variable, too, not only the VPI
    ("vpi_public", "reads a variable C code may write", """
  logic [7:0] pr  /*verilator public_flat_rw*/ = 8'd3;
  assign o = a ^ pr;
""", "", ["--vpi"]),
    # Nor if it affects the outputs, reading a sampled variable
    ("every_eval_sampled", "reads a variable written in a function", """
  logic [7:0] t  /*verilator public_flat_rd*/;
  always_comb t = $sampled(a);
  assign o = t + 8'd1;
"""),
    # Nor with a port its wrapper's import cannot pass as an integral value
    ("string_port", "ports not passed as integral values", """
  assign o = a + 8'(name.len());
""", "input string name, ", []),
    # Nor for an input whose changes are not detected, so whose readers run at every evaluation
    ("unpacked_input", "logic run at every evaluation with effects", """
  assign o = a;
  always_comb begin
    if (arr[0][0]) $display("[%0t] arr0=%0d", $time, arr[0]);
    assert (arr[1] != 8'd5) else $error("arr1 is 5 at %0t", $time);
  end
""", "input logic [7:0] arr[2], ", []),
    ("forceable_input", "reads a variable C code may write", """
  assign o = f;
  always_comb if (f[0]) $display("[%0t] f=%0d", $time, f);
""", "input logic [7:0] f  /*verilator forceable*/, ", []),
    ("no_ico_change_detect", "logic run at every evaluation with effects", """
  assign o = a;
  always_comb if (a[0]) $display("[%0t] a=%0d", $time, a);
""", "", ["-fno-ico-change-detect"]),
    ("dpi", "unrepeatable combinational logic", """
  import "DPI-C" function int dpic_noise();
  function automatic logic [7:0] noisy(input logic [7:0] v);
    return v + 8'(dpic_noise());
  endfunction
  assign o = noisy(a);
"""),
    ("random", "unrepeatable combinational logic", """
  assign o = a + 8'($random);
"""),
    # Deferred reports of a unique case, kept for the reactive region, are no data of the output
    ("deferred_unique", None, """
  logic [7:0] w;
  assign o = w;
  always_comb begin
    w = 8'd0;
    // verilator lint_off CASEINCOMPLETE
    unique case (a[1:0]) inside
      2'd0, 2'd1: w = 8'd1;
      2'd2: w = 8'd2;
    endcase
    // verilator lint_on CASEINCOMPLETE
  end
"""),
    # A select position assigned to a temporary, as it is costly to copy, is evaluated again
    ("guarded_position", None, """
  logic [406:0] trail;
  logic [4:0] jump [7];
  always_ff @(posedge clk) begin
    trail <= {trail[401:0], a[4:0]};
    for (int i = 0; i < 7; i++) jump[i] <= jump[i] ^ (a[4:0] + 5'(i));
  end
  assign o = 8'(trail[32'(jump[a[2:0]]) * 9 + 32'(jump[a[2:0] ^ 3'd5]) * 3
                      + 32'(jump[a[5:3]] ^ jump[a[6:4]]) + 32'(a[7:5])+:19]);
"""),
    ("export", "DPI exports", """
  assign o = a;
  export "DPI-C" function get;
  function int get();
    return 1;
  endfunction
"""),
    ("observed", "observed, reactive or postponed logic", """
  logic f;
  assign o = {7'd0, f};
  function void fail();
    f = 1'b1;
  endfunction
  always_comb assert #0 (a != 8'hfe) else fail();
"""),
    # A process waiting on its inputs resumes in the update that changes them
    ("waiting", None, """
  logic [7:0] w;
  assign o = w;
  initial forever begin
    @(a);
    w = a;
  end
"""),
    # An assertion disabled by a data input, whose sequence the update of the inputs then runs,
    # reads the controls of assertions only for its reports
    ("assert_disable_data", None, """
  logic v = 0;
  logic [7:0] n = 0;
  always_ff @(posedge clk) begin
    v <= a[0];
    n <= n + a;
  end
  assign o = n;
  assert property (@(posedge clk) disable iff (mute) n[2] ^ a[3] |=> ##[0:2] !v ##1 !n[1])
  else $error("failed");
""", "input mute, ", []),
    # Not when an output depends on what an assertion does: the controls change outside the
    # evaluation
    ("assert_action_output", "reads the controls of assertions", """
  logic [7:0] w;
  always_comb begin
    w = a;
    assert (a != 8'hfe) else w = 8'd0;
  end
  assign o = w;
"""),
    # Nor when what an assertion does decides an output through a jump
    ("assert_action_jump", "reads the controls of assertions", """
  logic [7:0] w;
  always_comb begin : lp
    w = a;
    assert (a[1]) else disable lp;
    w = ~a;
  end
  assign o = w;
"""),
    # Or through a call
    ("assert_action_call", "reads the controls of assertions", """
  logic [7:0] w;
  function automatic void failed(ref logic [7:0] r);
    /*verilator no_inline_task*/
    r = 8'd0;
  endfunction
  always_comb begin
    w = a;
    assert (a[1]) else failed(w);
  end
  assign o = w;
"""),
    # A process that suspends without delays resumes only on a change of what it waits on, which a
    # reused call, with the inputs of the previous one, does not bring, so it may read anything:
    # waiting on the clock
    ("wait_clock_random", None, """
  logic [7:0] w = 0;
  assign o = w;
  initial forever begin
    @(posedge clk);
    if ($urandom_range(0, 2) == 0) w = a;
  end
"""),
    # On a data input
    ("wait_data_random", None, """
  logic [7:0] w = 0;
  assign o = w;
  initial forever begin
    @(a);
    w = a + 8'($urandom_range(0, 6));
  end
"""),
    # On a condition
    ("wait_cond_random", None, """
  logic [7:0] w = 0;
  assign o = w;
  initial forever begin
    wait (a[0]);
    w = a + 8'($urandom_range(0, 6));
    @(posedge clk);
  end
"""),
    # On an edge of a signal of the block, as a gated clock
    ("wait_inner_random", None, """
  logic [7:0] w = 0;
  logic g = 0;
  always_ff @(posedge clk) g <= ~g;
  assign o = w;
  initial forever begin
    @(posedge g);
    w = a + 8'($urandom_range(0, 6));
  end
"""),
    # But what it waits on may not change without the evaluation seeing it, as the time
    ("wait_time", "a wait reads a value not predictable from its operands", """
  logic [7:0] w = 0;
  assign o = w;
  initial forever begin
    @(posedge $time[2]);
    w = a;
  end
"""),
    # A wait in a class method may resume on what other evaluations change
    ("suspendable", "suspendable logic", """
  class Waiter;
    logic [7:0] v;
    task automatic waitFor(logic [7:0] value);
      wait (v == value);
    endtask
  endclass
  Waiter wt = new;
  logic [7:0] w;
  assign o = w;
  always @(a) wt.v = a;
  initial forever begin
    wt.waitFor(8'h3);
    w = w + 8'd1;
    @(a);
  end
"""),
)

for case in CASES:
    name, reason, body = case[:3]
    # Extra ports, and flags
    ports, flags = case[3:] if len(case) > 3 else ("", [])
    mdir = test.obj_dir + "/" + name
    os.makedirs(mdir, exist_ok=True)
    filename = test.obj_dir + "/" + name + ".sv"
    header = "module blk (input clk, input [7:0] a, " + ports + "output [7:0] o);"
    test.write_wholefile(filename, header + body + "endmodule\n")
    test.run(logfile=mdir + "/compile.log",
             cmd=[
                 os.environ["VERILATOR_ROOT"] + "/bin/verilator", "--cc", "--timing", "--assert",
                 "--stats", "-fhier-reuse", "--lib-create", "blk", "--prefix", "Vblk", "-Mdir",
                 mdir, filename
             ] + flags)
    if reason:
        test.file_grep_not(mdir + "/blk.sv", r'dpi_cache')
        test.file_grep(mdir + "/Vblk__stats.txt",
                       r'library combinational results not reused, ' + reason)
    else:
        test.file_grep(mdir + "/blk.sv", r'/\*verilator dpi_cache\*/')
        test.file_grep_not(mdir + "/Vblk__stats.txt", r'not reused')

test.passes()
