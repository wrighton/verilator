// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A consecutive repetition range followed in a property by an element other than '##0' or '##1'
// and a boolean, or after a ranged cycle delay: each attempt fails once (IEEE 1800-2023 16.9.2,
// 16.14.1).

module t (
    input clk
);
  localparam int END = 100;
  localparam int NPROP = 14;

  int cyc = 0;
  localparam bit [127:0] V_A = 128'hcc7e6dba44f1410ee6092d5d51621c61;
  localparam bit [127:0] V_C = 128'hcc71925d837f8b85af872c5bb958b761;
  localparam bit [127:0] V_D = 128'h18409871c37fb8349c22ffd68781e620;
  localparam bit [127:0] V_E = 128'h504168093957107728e1a1e29ab24300;
  localparam bit [127:0] V_B = 128'h0444ac24c041906691004c8901804377;
  wire a = V_A[cyc];
  wire c = V_C[cyc];
  wire d = V_D[cyc];
  wire e = V_E[cyc];
  wire b = V_B[cyc];
  int fails[NPROP];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[*1:2] ##2 c))
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[*1:2] ##[1:2] c))
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[*1:2] ##1 c ##1 d))
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[*2:3] ##1 c[*2]))
  else ++fails[3];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((!e)[*1:3] ##0 c ##1 d))
  else ++fails[4];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (d ##[1:2] a[*1:2] ##1 c))
  else ++fails[5];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (d ##[1:2] a[*2:3] ##0 c))
  else ++fails[6];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[*1:2] ##2 c))
  else ++fails[7];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[*1:2] ##[1:2] c))
  else ++fails[8];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[*1:2] ##1 c ##1 d))
  else ++fails[9];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[*2:3] ##1 c[*2]))
  else ++fails[10];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((!e)[*1:3] ##0 c ##1 d))
  else ++fails[11];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (d ##[1:2] a[*1:2] ##1 c))
  else ++fails[12];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (d ##[1:2] a[*2:3] ##0 c))
  else ++fails[13];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 120) begin
      `checkd(fails[0], 23);
      `checkd(fails[1], 20);
      `checkd(fails[2], 26);
      `checkd(fails[3], 30);
      `checkd(fails[4], 22);
      `checkd(fails[5], 23);
      `checkd(fails[6], 28);
      `checkd(fails[7], 20);
      `checkd(fails[8], 20);
      `checkd(fails[9], 26);
      `checkd(fails[10], 28);
      `checkd(fails[11], 24);
      `checkd(fails[12], 23);
      `checkd(fails[13], 27);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
