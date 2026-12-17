// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The update of a nonblocking assignment with an intra-assignment delay a
// program thread executes is made in the Re-NBA region of the time slot it is
// due in (IEEE 1800-2023 4.4.2.8, 9.4.5), after the Reactive region, where a
// program thread resuming in that time slot reads the value before it.

class Cls;
  int v = 0;
  static int r = 0;
  // With reactive logic also calling it, its update keeps its coroutine
  static task upd_r(int val);
    r <= #2 val;
  endtask
endclass

module t;
  int a = 0;
  int seen_a = -1;
  time changed_a = 0;
  int m = 0;

  // A task of the module the program calls
  task automatic upd_m();
    m <= #2 1;
  endtask

`ifdef TEST_REACTIVE
  logic clk = 1'b0;
  initial #20 clk = 1'b1;
  assert property (@(posedge clk) 1) Cls::upd_r(2);
`endif

  // A module process resuming at 2 reads the value before the update
  initial begin
    #2;
    seen_a = a;
  end
  always @(a) changed_a = $time;
  // Also due when no program thread resumes
  time changed_z = 0;
  always @(p_i.z) changed_z = $time;

  p p_i ();
endmodule

program p;
  int b = 0;
  int d = 2;
  int x = 0;
  int y = 0;
  int arr[4];
  int i = 1;
  int o = 0;
  int z = 0;
  Cls c;

  initial begin
    c = new;
    t.a <= #2 1;
    b <= #(d) 1;
    d = 5;
    x <= #2 1;
    y <= #1 1;
    arr[i] <= #2 1;
    i = 2;
    c.v <= #2 1;
    o <= #2 1;
    z <= #4 1;
    t.upd_m();
    Cls::upd_r(1);
    #1;
    `checkd(y, 0);
    #1;
    `checkd(t.a, 0);
    `checkd(b, 0);
    `checkd(x, 0);
    `checkd(y, 1);
    `checkd(arr[1], 0);
    `checkd(c.v, 0);
    `checkd(t.m, 0);
    `checkd(Cls::r, 0);
    `checkd(o, 0);
    // Executed after the update due now, so made after it
    o <= 2;
    #1;
    `checkd(t.a, 1);
    `checkd(b, 1);
    `checkd(x, 1);
    `checkd(arr[1], 1);
    `checkd(arr[2], 0);
    `checkd(c.v, 1);
    `checkd(t.m, 1);
    `checkd(Cls::r, 1);
    `checkd(o, 2);
    `checkd(t.seen_a, 0);
    `checkd(t.changed_a, 2);
    #30;
`ifdef TEST_REACTIVE
    `checkd(Cls::r, 2);
`endif
    `checkd(z, 1);
    `checkd(t.changed_z, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endprogram
