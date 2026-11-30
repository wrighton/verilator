// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An asserted sequence 'or' of sequences of bounded length up to the alternatives it tracks
// fails once every operand has failed (IEEE 1800-2023 16.9.7), as does one with an operand that
// always matches or only waits. Each check is the number of attempts that fail, as a
// per-attempt reference model counts them.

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
  int fails[8];

  // Six alternatives
  assert property (@(posedge clk) c |-> ##[0:2] ((a ##1 b ##1 b) or (a ##1 b ##1 b ##1 b)))
  else ++fails[0];
  // Eight alternatives
  assert property (@(posedge clk) c |-> ##[0:3] ((a ##1 b) or (d ##1 b ##1 c)))
  else ++fails[1];
  // Four operands
  assert property (@(posedge clk) c |-> ((a ##1 b) or (d ##1 b ##1 c) or (b ##2 a) or (a ##3 d)))
  else ++fails[2];
  assert property (@(posedge clk) c |=> ##[0:2] ((a ##1 b) or (a ##1 b ##1 b)))
  else ++fails[3];
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 ((b ##1 b) or d)))
  else ++fails[4];
  // More alternatives, of which one always matches
  assert property (@(posedge clk) c |-> ##[0:4] ((a ##1 b) or (1'b1 ##1 1'b1)))
  else ++fails[5];
  // An operand that only waits
  assert property (@(posedge clk) c |-> (a ##1 b) or (##[1:$] d))
  else ++fails[6];
  assert property (@(posedge clk) c |-> (a ##1 b) or b [-> 1])
  else ++fails[7];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  always @(negedge clk) begin
    if (cyc == NCYC) begin
      `checkd(fails[0], 35);
      `checkd(fails[1], 26);
      `checkd(fails[2], 26);
      `checkd(fails[3], 30);
      `checkd(fails[4], 23);
      `checkd(fails[5], 0);
      `checkd(fails[6], 0);
      `checkd(fails[7], 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
