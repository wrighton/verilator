// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An intersect of a throughout and a sequence of several lengths matches where both match with
// the same start and end (IEEE 1800-2023 16.9.6, 16.9.9): here on the second tick of an attempt.
// The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int END = 200;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[9];
  wire b = crc[4] | crc[17];
  wire c = crc[8] | crc[23];
  wire d = crc[12] | crc[30];
  wire e = crc[16] | crc[37];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int passes = 0, fails = 0, expPasses = 0, expFails = 0;
  assert property (@(posedge clk) disable iff (cyc > END)
      (a throughout (b ##1 c)) intersect (d ##[0:2] e)) ++passes;
  else ++fails;

  // Sampled values of each tick
  bit ah[END + 8], bh[END + 8], ch[END + 8], dh[END + 8], eh[END + 8];
  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ah[cyc] = a;
      bh[cyc] = b;
      ch[cyc] = c;
      dh[cyc] = d;
      eh[cyc] = e;
    end
  end

  always @(negedge clk) begin
    if (cyc == END + 6) begin
      for (int s = 0; s < END; ++s) begin
        if (!(ah[s] && bh[s] && dh[s])) ++expFails;
        else if (ah[s+1] && ch[s+1] && eh[s+1]) ++expPasses;
        else ++expFails;
      end
      `checkd(passes, expPasses);
      `checkd(fails, expFails);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
