// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A throughout over a repetition after a ranged delay, in an implication consequent, passes and
// fails once for each attempt, at its first match (IEEE 1800-2023 16.9.9, 16.14.1), also with a
// pass action. The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int END = 200;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  int passes[4];
  int fails[4];

  assert property (@(posedge clk) disable iff (cyc > END) b |-> ##[0:1] (a throughout c[*2]))
    ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> ##[1:2] (a throughout c[*2]))
    ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) b |-> d ##[0:1] (a throughout c[*2]))
    ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) b |=> ##[0:1] (a throughout c[*2]))
    ++passes[3];
  else ++fails[3];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 10) begin
      `checkd(passes[0], 112);
      `checkd(fails[0], 88);
      `checkd(passes[1], 109);
      `checkd(fails[1], 90);
      `checkd(passes[2], 85);
      `checkd(fails[2], 115);
      `checkd(passes[3], 109);
      `checkd(fails[3], 90);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
