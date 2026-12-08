// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An 'or' of a concatenation of repetitions with a zero minimum count by ##2, and of another,
// as an antecedent of |->: `empty ##2 empty` is `1`, a match on the first tick (IEEE 1800-2023
// 16.9.2.1), which starts the consequent, while the empty match of the other starts none
// (F.5.3), so the property fails on its first tick.

module t;
  bit clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0];
  wire c = crc[9];
  wire d = crc[13];

  int fail_delay = 0;
  assert property (@(posedge clk) cyc == 1 |-> (((a [* 0: 1] ##2 c [* 0: 1]) or d [* 0: 1]) |-> cyc != 1))
  else fail_delay <= fail_delay + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 9) begin
      `checkd(fail_delay, 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
