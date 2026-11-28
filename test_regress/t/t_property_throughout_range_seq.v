// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A throughout over a fixed-length sequence of booleans after a ranged delay holds on the same
// ticks as the sequence with the guard conjoined into each tick (IEEE 1800-2023 16.9.9), so an
// attempt fails once, when all its candidates fail. Each check is the number of attempts that
// fail.

module t (
    input clk
);
  localparam int END = 150;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire b = crc[0] & crc[3];
  wire c = crc[5] | crc[9] | crc[11];
  wire d = crc[13] | crc[17];
  wire g = crc[21] | crc[25] | crc[29];
  int fails[6];
  // 53 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) ##[1:2] (g throughout (c ##1 d)))
  else ++fails[0];
  // 69 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) ##[1:2] (g throughout (c ##2 d)))
  else ++fails[1];
  // Known limit: 35 failures, where 18 attempts fail, as
  // an implication into it is not lowered per attempt
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ##[0:1] (g throughout (c ##1 d)))
  else ++fails[2];
  // 59 failures, as attempts fail
  assert property (@(posedge clk) disable iff (cyc > END) ##[1:3] (g throughout (c ##1 d ##1 c)))
  else ++fails[3];
  // Known limit: 29 failures, where 14 attempts fail, as
  // an implication into it is not lowered per attempt
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ##[1:2] (g throughout (d ##1 c)))
  else ++fails[4];
  // Known limit: 236 failures, where 145 attempts fail, as
  // a sequence of more than 32 ticks is not folded
  assert property (@(posedge clk) disable iff (cyc > END) ##[1:2] (g throughout (c ##40 d)))
  else ++fails[5];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 5) begin
      `checkd(fails[0], 53);
      `checkd(fails[1], 69);
      `checkd(fails[2], 35);
      `checkd(fails[3], 59);
      `checkd(fails[4], 29);
      `checkd(fails[5], 236);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
