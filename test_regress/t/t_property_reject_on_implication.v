// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A reject_on of an implication fails an attempt once when the abort condition holds before the
// attempt ends (IEEE 1800-2023 16.12.14), including on its first tick, and an attempt whose
// antecedent does not hold passes vacuously on its first tick (16.12.7) unless the abort
// condition holds there. Each check is the number of attempts that fail.

module t (
    input clk
);
  localparam int END = 200;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9] | crc[11];
  wire c = crc[13] | crc[17] | crc[19];
  wire e = crc[21] & crc[25] & crc[29];
  int fails[10];
  // 52 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) reject_on(e) (a |-> ##1 b))
  else ++fails[0];
  // 52 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) reject_on(e) (a |=> b))
  else ++fails[1];
  // 65 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) reject_on(e) (a |-> b ##1 c))
  else ++fails[2];
  // 63 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) sync_reject_on(e) (a |-> ##2 c))
  else ++fails[3];
  // 53 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) reject_on(e) (a |=> ##1 b))
  else ++fails[4];
  // Known limit: 83 failures, where 65 attempts fail, as a body with a
  // repetition or a ranged delay keeps a rejection for each of its vertices
  assert property (@(posedge clk) disable iff (cyc > END) reject_on(e) (a |-> b[*2]))
  else ++fails[5];
  // Known limit: 111 failures, where 93 attempts fail, as a body with a
  // repetition or a ranged delay keeps a rejection for each of its vertices
  assert property (@(posedge clk) disable iff (cyc > END) reject_on(e) (a |-> b[*3] ##1 c))
  else ++fails[6];
  // Known limit: 85 failures, where 67 attempts fail, as a body with a
  // repetition or a ranged delay keeps a rejection for each of its vertices
  assert property (@(posedge clk) disable iff (cyc > END) sync_reject_on(e) (a |=> b[*2]))
  else ++fails[7];
  // Known limit: 133 failures, where 54 attempts fail, as a body with a
  // repetition or a ranged delay keeps a rejection for each of its vertices
  assert property (@(posedge clk) disable iff (cyc > END) reject_on(e) (a |-> b[->3:5]))
  else ++fails[8];
  // Known limit: 55 failures, where 37 attempts fail, as a body with a
  // repetition or a ranged delay keeps a rejection for each of its vertices
  assert property (@(posedge clk) disable iff (cyc > END) reject_on(e) (a |-> ##[1:3] b))
  else ++fails[9];
  // Vacuous passes on ticks 0 to 3, passes on ticks 5, 8 and 9, and the attempts started on
  // ticks 5 and 6 failing on the abort on tick 6
  int dpasses = 0, dfails = 0;
  assert property (@(posedge clk) disable iff (cyc > 9) reject_on(cyc == 6) (cyc >= 4 |-> ##1 1'b1))
    ++dpasses;
  else ++dfails;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 5) begin
      `checkd(fails[0], 52);
      `checkd(fails[1], 52);
      `checkd(fails[2], 65);
      `checkd(fails[3], 63);
      `checkd(fails[4], 53);
      `checkd(fails[5], 83);
      `checkd(fails[6], 111);
      `checkd(fails[7], 85);
      `checkd(fails[8], 133);
      `checkd(fails[9], 55);
      `checkd(dpasses, 7);
      `checkd(dfails, 2);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
