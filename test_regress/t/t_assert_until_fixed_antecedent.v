// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An until after a fixed-length antecedent of one match, also of a fusion, fails once for
// each attempt, also when attempts fail on one tick (IEEE 1800-2023 16.12.7, 16.12.12): a and
// b hold at 4 and 5, c from 5 to 7, and a to 9, so the until_with of each attempt from 4 and 5
// fails at 8, where c falls while a holds; after a ##1 1'b1, also those from 6 fail at 8, and
// those from 7, 8 and 9 at 9, 10 and 11.

module t (
    input clk
);
  int cyc = 0;
  wire a = cyc >= 4 && cyc <= 9;
  wire b = cyc == 4 || cyc == 5;
  wire c = cyc >= 5 && cyc <= 7;
  int fusionFails[16];
  int booleanFails[16];
  int delayFails[16];

  assert property (@(posedge clk) ((a) ##0 (b)) |=> ((c) until_with (!a)))
  else ++fusionFails[$sampled(cyc)];
  assert property (@(posedge clk) (a && b) |=> ((c) until_with (!a)))
  else ++booleanFails[$sampled(cyc)];
  assert property (@(posedge clk) ((a) ##1 (1'b1)) |=> ((c) until_with (!a)))
  else ++delayFails[$sampled(cyc)];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 14) begin
      for (int t = 0; t < 16; ++t) begin
        `checkd(fusionFails[t], t == 8 ? 2 : 0);
        `checkd(booleanFails[t], t == 8 ? 2 : 0);
        `checkd(delayFails[t], t == 8 ? 3 : t >= 9 && t <= 11 ? 1 : 0);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
