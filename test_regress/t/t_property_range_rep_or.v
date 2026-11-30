// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A consecutive repetition range of a boolean in the operand of a bounded ranged cycle delay is
// the 'or' of its counts (IEEE 1800-2023 16.9.2, 16.9.7), whose attempts fail once none of
// their candidates can match. Each check is the number of attempts that fail, as a per-attempt
// reference model counts them.

module t (
    input clk
);
  localparam int NCYC = 100;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[1];
  wire b = crc[3] & crc[4];
  wire c = crc[5] ^ crc[7];
  wire d = crc[9] & crc[11];
  int fails[7];

  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [* 1:2]))
  else ++fails[0];
  assert property (@(posedge clk) c |-> ##[1:3] (b [* 1:2] ##1 a))
  else ++fails[1];
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 b [* 1:2] ##1 d))
  else ++fails[2];
  // A repetition of a fixed count under an 'or'
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 (b [* 2] or d)))
  else ++fails[3];
  assert property (@(posedge clk) c |=> ##[1:2] (b [* 1:2] ##1 a ##1 c [* 2]))
  else ++fails[4];
  assert property (@(posedge clk) a |-> ##[1:2] b [* 1:2] ##1 a)
  else ++fails[5];
  // Eight alternatives
  assert property (@(posedge clk) c |-> ##[0:3] (a ##1 b [* 1:2]))
  else ++fails[6];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  always @(negedge clk) begin
    if (cyc == NCYC) begin
      `checkd(fails[0], 30);
      `checkd(fails[1], 28);
      `checkd(fails[2], 46);
      `checkd(fails[3], 23);
      `checkd(fails[4], 46);
      `checkd(fails[5], 46);
      `checkd(fails[6], 26);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
