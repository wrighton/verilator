// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A local variable assigned a value with side effects is evaluated once on each tick of its
// match item, also when the outcomes of the property are counted again for its actions: with
// the fail action only, and with the pass and fail actions, also for a clock faster than the
// time unit, and for two clock events in one time step
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  int x = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0], b = crc[4], c = crc[8];
  int calls[10];
  function automatic int g(int k);
    ++calls[k];
    return x;
  endfunction
  int fails[10], passes[10];
  // verilator lint_off SIDEEFFECT
  property p0;
    int v;
    @(posedge clk) (1, v = g(0)) ##0 ((v == x) & b);
  endproperty
  property p1;
    int v;
    @(posedge clk) (1, v = g(1)) ##0 (v == x) ##1 b;
  endproperty
  property p2;
    int v;
    @(posedge clk) (1, v = g(2)) ##0 ((v == x) & c) ##2 a;
  endproperty
  property p3;
    int v;
    @(posedge clk) (1, v = g(3)) ##0 (v == x) ##1 (b || c);
  endproperty
  property p4;
    int v;
    @(posedge clk) disable iff (cyc > 100) (1, v = g(4)) ##0 ((v == x) & b) ##1 c;
  endproperty
  property p5;
    int v;
    @(posedge clk) (1, v = g(5)) ##0 ((v == x) & b);
  endproperty
  property p6;
    int v;
    @(posedge clk) (1, v = g(6)) ##0 (v == x) ##1 b;
  endproperty
  property p7;
    int v;
    @(posedge clk) (1, v = g(7)) ##0 ((v == x) & c) ##2 a;
  endproperty
  property p8;
    int v;
    @(posedge clk) (1, v = g(8)) ##0 (v == x) ##1 (b || c);
  endproperty
  property p9;
    int v;
    @(posedge clk) disable iff (cyc > 100) (1, v = g(9)) ##0 ((v == x) & b) ##1 c;
  endproperty
  // A clock of several ticks per time unit, and a clock of two events per time step
  logic fclk = 0;
  always #0.1 fclk = ~fclk;
  logic gclk = 0;
  initial
    forever begin
      #5 gclk = 1;
      #0 gclk = 0;
      #0 gclk = 1;
      #5 gclk = 0;
    end
  int fticks = 0, gticks = 0;
  int fcalls = 0, gcalls = 0;
  int fpasses = 0, ffails = 0, gpasses = 0, gfails = 0, fexp = 0, gexp = 0;
  wire fb = fticks[0], gb = gticks[0];
  function automatic int fg();
    ++fcalls;
    return fticks;
  endfunction
  function automatic int gg();
    ++gcalls;
    return gticks;
  endfunction
  property pf;
    int v;
    @(posedge fclk) (1, v = fg()) ##0 ((v == fticks) & fb);
  endproperty
  property pg;
    int v;
    @(posedge gclk) (1, v = gg()) ##0 ((v == gticks) & gb);
  endproperty
  // verilator lint_on SIDEEFFECT
  assert property (p0)
  else fails[0]++;
  assert property (p1)
  else fails[1]++;
  assert property (p2)
  else fails[2]++;
  assert property (p3)
  else fails[3]++;
  assert property (p4)
  else fails[4]++;
  assert property (p5) passes[5]++;
  else fails[5]++;
  assert property (p6) passes[6]++;
  else fails[6]++;
  assert property (p7) passes[7]++;
  else fails[7]++;
  assert property (p8) passes[8]++;
  else fails[8]++;
  assert property (p9) passes[9]++;
  else fails[9]++;

  assert property (pf) ++fpasses;
  else ++ffails;
  assert property (pg) ++gpasses;
  else ++gfails;
  // The clock events, and the expected passes, each attempt passing where its b holds
  int fevents = 0, gevents = 0;
  always @(posedge fclk) begin
    ++fevents;
    fexp += int'(fb);
    fticks <= fticks + 1;
  end
  always @(posedge gclk) begin
    ++gevents;
    gexp += int'(gb);
    gticks <= gticks + 1;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    x <= x + 3;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 120) begin
      `checkd(calls[0], 120);
      `checkd(fails[0], 58);
      `checkd(calls[1], 120);
      `checkd(fails[1], 58);
      `checkd(calls[2], 120);
      `checkd(fails[2], 89);
      `checkd(calls[3], 120);
      `checkd(fails[3], 30);
      `checkd(calls[4], 101);
      `checkd(fails[4], 73);
      `checkd(calls[5], 120);
      `checkd(passes[5], 62);
      `checkd(fails[5], 58);
      `checkd(calls[6], 120);
      `checkd(passes[6], 61);
      `checkd(fails[6], 58);
      `checkd(calls[7], 120);
      `checkd(passes[7], 29);
      `checkd(fails[7], 89);
      `checkd(calls[8], 120);
      `checkd(passes[8], 89);
      `checkd(fails[8], 30);
      `checkd(calls[9], 101);
      `checkd(passes[9], 28);
      `checkd(fails[9], 73);
      `checkd(fcalls, fevents);
      `checkd(fpasses, fexp);
      `checkd(ffails, fevents - fexp);
      `checkd(gcalls, gevents);
      `checkd(gpasses, gexp);
      `checkd(gfails, gevents - gexp);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
