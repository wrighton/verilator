// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A goto repetition followed by a range of counts (see t_assert_goto_rep_fallback): each attempt
// fails once (IEEE 1800-2023 16.14.1). The stimulus is sparse, then even, then dense.

module t (
    input clk
);
  localparam int END = 100;
  localparam int NPROP = 16;

  int cyc = 0;
  localparam bit [127:0] V_A = 128'h9f94ffcedafbb5ad4f3634a408c88ae0;
  localparam bit [127:0] V_C = 128'hd6bbf79ccff5a3943edbf14c4c08c824;
  localparam bit [127:0] V_D = 128'h7f9effecdeffff22cec92c9810222072;
  localparam bit [127:0] V_E = 128'hffbfbbfdffff140bb43b87811100c085;
  localparam bit [127:0] V_B = 128'h2212031112c00a35ed44a35d18000124;
  wire a = V_A[cyc];
  wire c = V_C[cyc];
  wire d = V_D[cyc];
  wire e = V_E[cyc];
  wire b = V_B[cyc];
  int fails[NPROP];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->1] ##1 (c[*0:1] ##[1:2] d)))
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->1] ##1 (c[*1:2] ##2 d)))
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->1] ##1 (c[->1:2] ##1 d)))
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->1] ##1 (d ##[1:2] c[*1:2] ##1 e)))
  else ++fails[3];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->2] ##1 (c[*0:1] ##[1:2] d)))
  else ++fails[4];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->2] ##1 (c[*1:2] ##2 d)))
  else ++fails[5];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->2] ##1 (c[->1:2] ##1 d)))
  else ++fails[6];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->2] ##1 (d ##[1:2] c[*1:2] ##1 e)))
  else ++fails[7];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->1] ##1 (c[*0:1] ##[1:2] d)))
  else ++fails[8];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->1] ##1 (c[*1:2] ##2 d)))
  else ++fails[9];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->1] ##1 (c[->1:2] ##1 d)))
  else ++fails[10];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->1] ##1 (d ##[1:2] c[*1:2] ##1 e)))
  else ++fails[11];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->2] ##1 (c[*0:1] ##[1:2] d)))
  else ++fails[12];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->2] ##1 (c[*1:2] ##2 d)))
  else ++fails[13];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->2] ##1 (c[->1:2] ##1 d)))
  else ++fails[14];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->2] ##1 (d ##[1:2] c[*1:2] ##1 e)))
  else ++fails[15];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 120) begin
      `checkd(fails[0], 4);
      `checkd(fails[1], 21);
      `checkd(fails[2], 6);
      `checkd(fails[3], 21);
      `checkd(fails[4], 4);
      `checkd(fails[5], 21);
      `checkd(fails[6], 7);
      `checkd(fails[7], 18);
      `checkd(fails[8], 4);
      `checkd(fails[9], 25);
      `checkd(fails[10], 5);
      `checkd(fails[11], 22);
      `checkd(fails[12], 6);
      `checkd(fails[13], 19);
      `checkd(fails[14], 8);
      `checkd(fails[15], 18);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
