// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// $assertkill and $asserton between clock edges, governing the attempts of the next edge: an
// attempt in flight at the kill ends without a result, and the attempt on the edge after
// $asserton starts (IEEE 1800-2023 20.11), for the attempts of the operands of a property 'or'
// as for those of a plain implication. The controls are between the edges, as on a clock edge
// they race the evaluation of the assertions.

module t (
    input clk
);
  int cyc = 0;
  logic a = 0, b = 0, c = 0, e = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= cyc % 5 == 1;
    c <= cyc != 34;
    b <= cyc % 3 != 0;
    e <= cyc % 7 == 2;
  end
  always @(negedge clk) begin
    if (cyc == 30) $assertkill;
    if (cyc == 32) $asserton;
  end

  int p_plain = 0, f_plain = 0;
  assert property (@(posedge clk) a |-> ##8 c) p_plain++;
  else f_plain++;
  // A property 'or' of an operand never passing, so of the same attempts
  int p_operands = 0, f_operands = 0;
  assert property (@(posedge clk) (a |-> ##8 c) or (not 1'b1)) p_operands++;
  else f_operands++;
  int p_or_not = 0, f_or_not = 0, p_or_not_range = 0, f_or_not_range = 0;
  assert property (@(posedge clk) e or not (a ##1 b)) p_or_not++;
  else f_or_not++;
  assert property (@(posedge clk) c or not (a ##[1:3] b)) p_or_not_range++;
  else f_or_not_range++;

  always @(posedge clk) begin
    if (cyc == 60) begin
      `checkd(f_plain, 0);
      `checkd(p_plain, 54);
      `checkd(p_operands, p_plain);
      `checkd(f_operands, 0);
      `checkd(p_or_not, 52);
      `checkd(f_or_not, 6);
      `checkd(p_or_not_range, 58);
      `checkd(f_or_not_range, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
