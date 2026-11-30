// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An implication in the consequent of an implication after an antecedent of several matches,
// of an assertion with no pass action, whose innermost consequent is a goto repetition of a
// boolean: that consequent waits for its matches and never fails (IEEE 1800-2023 16.9.2,
// 16.12.7), so the assertion fails never
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[5];
  wire b = crc[9] & crc[11];
  wire c = crc[13] | crc[14] | crc[15];
  wire d = crc[20] ^ crc[21];
  wire e = crc[30] & crc[33];
  wire f = crc[40] | crc[41];
  wire dis = crc[50] & crc[51] & crc[52] & crc[53];
  int fails = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 200) begin
      `checkd(fails, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  assert property (@(posedge clk) disable iff (dis) !e ##[1:2] b |-> c |=> a [-> 2])
  else ++fails;
  assert property (@(posedge clk) e ##[1:2] b |=> a |-> c [-> 1:3])
  else ++fails;
  assert property (@(posedge clk) b ##[1:2] !f |=> !d ##1 f |-> e [-> 2:3])
  else ++fails;
  assert property (@(posedge clk) disable iff (dis) !f ##[1:2] e |-> e |-> !a [-> 2:3])
  else ++fails;
  assert property (@(posedge clk) !d ##[1:2] d |=> !c |-> c [-> 2])
  else ++fails;
  assert property (@(posedge clk) d ##[1:2] f |-> b ##1 !a |=> d [-> 2:3])
  else ++fails;
  assert property (@(posedge clk) b ##[1:2] f |-> e |-> c |-> d [-> 2:3])
  else ++fails;
  assert property (@(posedge clk) !d ##[1:2] a |=> e |=> d [-> 2])
  else ++fails;
  assert property (@(posedge clk) disable iff (dis) b ##[1:2] c |-> d |-> !a [-> 2:3])
  else ++fails;
  assert property (@(posedge clk) a ##[1:2] c |=> !d |-> !f [-> 1:2])
  else ++fails;
  assert property (@(posedge clk) c ##[1:2] b |-> b |=> e [-> 1:3])
  else ++fails;
  assert property (@(posedge clk) !e ##[1:2] a |=> (a [= 2] ##1 a |-> e [-> 1]))
  else ++fails;
endmodule
