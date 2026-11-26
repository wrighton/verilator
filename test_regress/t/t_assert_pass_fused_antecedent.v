// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire b = crc[0] | crc[3];
  wire c = crc[5] | crc[9];

  // The end of an antecedent fusing two steps on one tick reads the state of its vertices,
  // which must stay with them
  int passes = 0, fails = 0;
  assert property (@(posedge clk) (b ##0 c) |=> c) ++passes;
  else ++fails;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 40) begin
      if (passes == 0 || fails == 0) `stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
