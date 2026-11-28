// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A ranged delay of a fixed-length sequence holds when any of its alternatives matches, and an
// attempt fails once, on the tick its last alternative fails (IEEE 1800-2023 16.9.2, 16.12.2).
// Each pair of checks is the number of failing attempts and the sum of the ticks they fail on.

module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] & crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[19] | crc[23];
  wire e = crc[25] & crc[27];
  int fails[7];
  int ticks[7];
  // 14 failures, as attempts fail, on the ticks their last alternatives fail
  assert property (@(posedge clk) disable iff (cyc > 150) a |-> ##[1:2] (c ##1 d))
  else begin
    ++fails[0];
    ticks[0] += $sampled(cyc);
  end
  // 1 failures, as attempts fail, on the ticks their last alternatives fail
  assert property (@(posedge clk) disable iff (cyc > 150) a |=> ##[0:2] (b ##1 c))
  else begin
    ++fails[1];
    ticks[1] += $sampled(cyc);
  end
  // 23 failures, as attempts fail, on the ticks their last alternatives fail
  assert property (@(posedge clk) disable iff (cyc > 150) a |-> b ##[1:2] (c ##1 d))
  else begin
    ++fails[2];
    ticks[2] += $sampled(cyc);
  end
  // 44 failures, as attempts fail, on the ticks their last alternatives fail
  assert property (@(posedge clk) disable iff (cyc > 150) ##[1:2] (c ##1 d))
  else begin
    ++fails[3];
    ticks[3] += $sampled(cyc);
  end
  // 3 failures, as attempts fail, on the ticks their last alternatives fail
  assert property (@(posedge clk) disable iff (cyc > 150) a |-> ##[1:3] (c ##2 d))
  else begin
    ++fails[4];
    ticks[4] += $sampled(cyc);
  end
  // 10 failures, as attempts fail, on the ticks their last alternatives fail
  assert property (@(posedge clk) disable iff (cyc > 150) a |-> (##[0:1] b) ##1 c)
  else begin
    ++fails[5];
    ticks[5] += $sampled(cyc);
  end
  // 1 failures, as attempts fail, on the ticks their last alternatives fail
  assert property (@(posedge clk) disable iff (cyc > 150) a |-> (1 ##[1:3] b) ##1 c)
  else begin
    ++fails[6];
    ticks[6] += $sampled(cyc);
  end
  // A nested implication passes vacuously on its first tick when its antecedent does not
  // hold, also with a consequent tracked per attempt: 148 passes, on ticks summing to 11087
  int passes = 0;
  int passTicks = 0;
  assert property (@(posedge clk) disable iff (cyc > 150) a |-> (e |=> ##[0:1] (c ##1 d))) begin
    ++passes;
    passTicks += $sampled(cyc);
  end
  else;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 162) begin
      `checkd(fails[0], 14);
      `checkd(ticks[0], 1148);
      `checkd(fails[1], 1);
      `checkd(ticks[1], 106);
      `checkd(fails[2], 23);
      `checkd(ticks[2], 1717);
      `checkd(fails[3], 44);
      `checkd(ticks[3], 3288);
      `checkd(fails[4], 3);
      `checkd(ticks[4], 162);
      `checkd(fails[5], 10);
      `checkd(ticks[5], 671);
      `checkd(fails[6], 1);
      `checkd(ticks[6], 106);
      `checkd(passes, 148);
      `checkd(passTicks, 11087);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
