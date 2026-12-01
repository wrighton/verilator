// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A property of more states than the attempts of an assertion are told apart by is still
// lowered, with a note, also a sequence of a cover sequence

module t (
    input clk
);
  int cyc = 0;
  logic a = 0, b = 0, c = 0;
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

  assert property (@(posedge clk) a [= 1:40] ##1 b [= 1:40] |-> c)
  else $display("fail");
  cover sequence (@(posedge clk) b [+] ##1 (a ##1 c) [* 40]);
  // Also of a consequent under an abort, a tick after the antecedent of an implication under it
  assert property (@(posedge clk) a |-> sync_accept_on (b) (c |=> b ##[1:$] a ##[1:61] c));
endmodule
