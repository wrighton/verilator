// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An asserted sequence 'or' with an operand ending in, or having, a ranged cycle delay or a
// consecutive repetition range: an attempt fails once every operand has failed (IEEE 1800-2023
// 16.9.7, 16.12.2). Operands of more than eight alternatives, or with a repetition of more than
// 32, keep the merge vertex, which does not fail. The stimulus is sparse, then even, then
// dense. Each check is the number of attempts that fail.

module t (
    input clk
);
  localparam int END = 100;
  localparam int NPROP = 27;

  int cyc = 0;
  localparam bit [127:0] V_A = 128'hfb3fbf33f3f9506d3ba9e65030147080;
  localparam bit [127:0] V_C = 128'h2ff57ff15eff8984367dec04c0014040;
  localparam bit [127:0] V_D = 128'hcffb8fddf9f3887098da8d18180bc012;
  localparam bit [127:0] V_E = 128'h9cfddebfd4fcf3f597a98b0000d1a802;
  localparam bit [127:0] V_B = 128'h00552219423cb360180082594d10291e;
  wire a = V_A[cyc];
  wire c = V_C[cyc];
  wire d = V_D[cyc];
  wire e = V_E[cyc];
  wire b = V_B[cyc];
  int fails[NPROP];
  // One attempt, on tick 1, in which every operand fails, also under first_match: 1 failure each
  wire w_a = cyc == 1;
  bit w_b = 0, w_c = 0, w_d = 0;
  int w_fails = 0, w_firstFails = 0;
  assert property (@(posedge clk) w_a |-> ((w_b ##1 w_c) or (w_c ##[1:2] w_d))) else ++w_fails;
  assert property (@(posedge clk) w_a |-> first_match((w_b ##1 w_c) or (w_c ##[1:2] w_d)))
  else ++w_firstFails;
  // 61 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (a ##[0:1] c) or (d ##1 c))
  else ++fails[0];
  // 21 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((a ##[0:1] c) or (d ##1 c)))
  else ++fails[1];
  // 21 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((a ##[0:1] c) or (d ##1 c)))
  else ++fails[2];
  // 56 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (a ##[0:1] c) or (d ##2 c))
  else ++fails[3];
  // 19 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((a ##[0:1] c) or (d ##2 c)))
  else ++fails[4];
  // 19 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((a ##[0:1] c) or (d ##2 c)))
  else ++fails[5];
  // 50 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (a ##[1:2] c) or (e ##[0:2] c))
  else ++fails[6];
  // 16 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((a ##[1:2] c) or (e ##[0:2] c)))
  else ++fails[7];
  // 16 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((a ##[1:2] c) or (e ##[0:2] c)))
  else ++fails[8];
  // 51 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (c[*1:2] ##1 d) or (e ##[0:2] c))
  else ++fails[9];
  // 17 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((c[*1:2] ##1 d) or (e ##[0:2] c)))
  else ++fails[10];
  // 18 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((c[*1:2] ##1 d) or (e ##[0:2] c)))
  else ++fails[11];
  // 63 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 e ##[0:1] d) or (d ##2 c))
  else ++fails[12];
  // 22 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((a ##1 e ##[0:1] d) or (d ##2 c)))
  else ++fails[13];
  // 20 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((a ##1 e ##[0:1] d) or (d ##2 c)))
  else ++fails[14];
  // Known limit: no failure, where 57 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (a[*1:9] ##[0:1] c) or (d ##1 c))
  else ++fails[15];
  // Known limit: no failure, where 20 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((a[*1:9] ##[0:1] c) or (d ##1 c)))
  else ++fails[16];
  // Known limit: no failure, where 19 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((a[*1:9] ##[0:1] c) or (d ##1 c)))
  else ++fails[17];
  // Known limit: no failure, where 61 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (a ##[0:1] c[*1:9]) or (d ##1 c))
  else ++fails[18];
  // Known limit: no failure, where 21 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((a ##[0:1] c[*1:9]) or (d ##1 c)))
  else ++fails[19];
  // Known limit: no failure, where 21 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((a ##[0:1] c[*1:9]) or (d ##1 c)))
  else ++fails[20];
  // Known limit: no failure, where 80 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (a[*40:41]) or (d ##1 c))
  else ++fails[21];
  // Known limit: no failure, where 27 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((a[*40:41]) or (d ##1 c)))
  else ++fails[22];
  // Known limit: no failure, where 26 attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((a[*40:41]) or (d ##1 c)))
  else ++fails[23];
  // 56 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 (c or (d ##1 c))) or (e ##[1:2] c))
  else ++fails[24];
  // 18 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ((a ##1 (c or (d ##1 c))) or (e ##[1:2] c)))
  else ++fails[25];
  // 18 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ((a ##1 (c or (d ##1 c))) or (e ##[1:2] c)))
  else ++fails[26];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 120) begin
      `checkd(fails[0], 61);
      `checkd(fails[1], 21);
      `checkd(fails[2], 21);
      `checkd(fails[3], 56);
      `checkd(fails[4], 19);
      `checkd(fails[5], 19);
      `checkd(fails[6], 50);
      `checkd(fails[7], 16);
      `checkd(fails[8], 16);
      `checkd(fails[9], 51);
      `checkd(fails[10], 17);
      `checkd(fails[11], 18);
      `checkd(fails[12], 63);
      `checkd(fails[13], 22);
      `checkd(fails[14], 20);
      `checkd(fails[15], 0);
      `checkd(fails[16], 0);
      `checkd(fails[17], 0);
      `checkd(fails[18], 0);
      `checkd(fails[19], 0);
      `checkd(fails[20], 0);
      `checkd(fails[21], 0);
      `checkd(fails[22], 0);
      `checkd(fails[23], 0);
      `checkd(fails[24], 56);
      `checkd(fails[25], 18);
      `checkd(fails[26], 18);
      `checkd(w_fails, 1);
      `checkd(w_firstFails, 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
