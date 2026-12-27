// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A process forked before a nonblocking assignment of the forking procedure reads the value
// from before the edge, as it runs in the active region, before the NBA updates (IEEE 1800-2023
// 9.3.2, 4.4.2.2). No #0 anywhere: one would move the logic to another region.

module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;

  task automatic set(output int z, input int v);
    z = v;
  endtask
  function automatic int get(int v);
    return v;
  endfunction

  // Test: the child assigns with '<='
  int r1 = 100, z1 = 0;
  always @(posedge clk) begin
    fork
      z1 <= r1;
    join_none
    r1 <= cyc + 1000;
  end

  // Test: the child assigns with '='
  int r2 = 100, z2 = 0;
  always @(posedge clk) begin
    fork
      z2 = r2;
    join_none
    r2 <= cyc + 1000;
  end

  // Test: the child passes the value to a task
  int r3 = 100, z3 = 0;
  always @(posedge clk) begin
    fork
      set(z3, r3);
    join_none
    r3 <= cyc + 1000;
  end

  // Test: the child reads through a function
  int r4 = 100, z4 = 0;
  always @(posedge clk) begin
    fork
      z4 = get(r4);
    join_none
    r4 <= cyc + 1000;
  end

  // Test: two children, one waiting first
  int r5 = 100, z5 = 0, w5 = 0;
  always @(posedge clk) begin
    fork
      z5 = r5;
      begin
        #1 w5 = r5;
      end
    join_none
    r5 <= cyc + 1000;
  end

  // Test: an always_ff, the update under a condition
  int r6 = 100, z6 = 0;
  bit en = 1;
  always_ff @(posedge clk) begin
    fork
      z6 <= r6;
    join_none
    if (en) r6 <= cyc + 1000;
  end

  int prev = 100;
  always @(negedge clk) begin
    `checkd(z1, prev);
    `checkd(z2, prev);
    `checkd(z3, prev);
    `checkd(z4, prev);
    `checkd(z5, prev);
    `checkd(w5, r5);
    `checkd(z6, prev);
    prev = r1;
    cyc = cyc + 1;
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
