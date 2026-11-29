// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A property of more states than the attempts of an assertion are told apart by is still
// lowered, with a note

module t (
    input clk
);
  int cyc = 0;
  logic a = 0, b = 0, c = 0;
  logic [11:0] s = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= cyc % 4 == 1;
    b <= cyc % 3 != 0;
    c <= cyc % 5 != 2;
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  assert property (@(posedge clk) a [-> 1:70] ##1 b |-> c)
  else $display("fail");
  // Alternatives fused one after another multiply their transitions, beyond the limit of them
  assert property (@(posedge clk) a [-> 1:2] |-> (s[0] or s[1] or s[2] or s[3])
                   ##0 (s[4] or s[5] or s[6] or s[7]) ##0 (s[8] or s[9] or s[10] or s[11])
                   ##0 (s[0] or s[2] or s[4] or s[6]) ##0 (s[1] or s[3] or s[5] or s[7])
                   ##0 (s[8] or s[10] or s[1] or s[5]) ##1 c);
  // So do intersected operands
  assert property (@(posedge clk) a [-> 1:2] |-> (1'b1 ##0 (s[0] or s[1] or s[2] or s[3])
                   ##0 (s[4] or s[5] or s[6] or s[7]) ##0 (s[8] or s[9] or s[10] or s[11])
                   ##0 (s[0] or s[2] or s[4] or s[6])) intersect (1'b1 ##0 (s[1] or s[3] or s[5]
                   or s[7]) ##0 (s[8] or s[10] or s[1] or s[5]) ##0 (s[9] or s[11] or s[2] or s[4])
                   ##0 (s[3] or s[6] or s[9] or s[0])));
endmodule
