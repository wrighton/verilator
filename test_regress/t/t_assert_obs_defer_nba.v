// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The action of an observed deferred assertion runs in the Reactive region, and its nonblocking
// assignments update in the Re-NBA region (IEEE 1800-2023 4.4.2.8)
class Counter;
  int n;
  function void bump();
    n <= n + 1;
  endfunction
endclass

module t;
  bit clk;
  int calls;
  int x;
  int y;
  event e;
  int fired;
  function automatic void f();
    ++calls;
    x <= x + 1;
  endfunction
  // Called by the action of an observed deferred assertion, and by clocked logic
  function automatic void g();
    y <= y + 1;
  endfunction
  function automatic void h();
    ->>e;
  endfunction
  // A method called by both
  Counter c = new;
  // A process forked by the action starts in the Reactive region, and continues in the Active
  // region set after it suspends
  int fy;
  int fz;
  task automatic spawn();
    fork
      begin
        fy <= fy + 1;
        #1 fz = fy;
        fy <= fy + 10;
      end
    join_none
  endtask
  always @(posedge clk) assert #0 (0) else f();
  always @(posedge clk) assert #0 (0) else g();
  always @(posedge clk) g();
  always @(posedge clk) assert #0 (0) else h();
  always @(e) ++fired;
  always @(posedge clk) assert #0 (0) else c.bump();
  always @(posedge clk) c.bump();
  always @(posedge clk) assert #0 (0) else spawn();

  initial begin
    #1 clk = 1;
    #1 clk = 0;
    #1 clk = 1;
    #2;
    `checkd(calls, 2);
    `checkd(x, 2);
    `checkd(y, 4);
    `checkd(fired, 2);
    `checkd(c.n, 4);
    `checkd(fy, 22);
    `checkd(fz, 12);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
