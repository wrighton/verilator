// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A goto repetition range followed by a later sequence element: each attempt fails once, when
// no match of the range can still lead to a match of the sequence (IEEE 1800-2023 16.9.2,
// 16.14.1)

module t (
    input clk
);
  localparam int END = 100;
  localparam int NPROP = 16;

  int cyc = 0;
  localparam bit [127:0] V_A = 128'h3a03f0ef170eba3f953a7a312a88f8f0;
  localparam bit [127:0] V_C = 128'h13f9bb67ca963ea7ae25c4072492a659;
  localparam bit [127:0] V_D = 128'he4c1d2fee0c25f3690a02149760c9e83;
  localparam bit [127:0] V_E = 128'h461157ef2031180f34860350f806b7d9;
  localparam bit [127:0] V_B = 128'h0821404bb001000c012c03a822768214;
  wire a = V_A[cyc];
  wire c = V_C[cyc];
  wire d = V_D[cyc];
  wire e = V_E[cyc];
  wire b = V_B[cyc];
  int fails[NPROP];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->1:2] ##1 c))
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->1:2] ##1 c[*2]))
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->1:2] ##[1:2] c))
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->1:2] ##1 c ##1 d))
  else ++fails[3];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->2:3] ##1 c))
  else ++fails[4];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->2:3] ##1 c[*2]))
  else ++fails[5];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->2:3] ##[1:2] c))
  else ++fails[6];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> (a[->2:3] ##1 c ##1 d))
  else ++fails[7];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->1:2] ##1 c))
  else ++fails[8];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->1:2] ##1 c[*2]))
  else ++fails[9];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->1:2] ##[1:2] c))
  else ++fails[10];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->1:2] ##1 c ##1 d))
  else ++fails[11];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->2:3] ##1 c))
  else ++fails[12];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->2:3] ##1 c[*2]))
  else ++fails[13];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->2:3] ##[1:2] c))
  else ++fails[14];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> (a[->2:3] ##1 c ##1 d))
  else ++fails[15];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 120) begin
      `checkd(fails[0], 2);
      `checkd(fails[1], 21);
      `checkd(fails[2], 1);
      `checkd(fails[3], 20);
      `checkd(fails[4], 5);
      `checkd(fails[5], 25);
      `checkd(fails[6], 0);
      `checkd(fails[7], 20);
      `checkd(fails[8], 4);
      `checkd(fails[9], 23);
      `checkd(fails[10], 1);
      `checkd(fails[11], 20);
      `checkd(fails[12], 6);
      `checkd(fails[13], 22);
      `checkd(fails[14], 1);
      `checkd(fails[15], 20);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
