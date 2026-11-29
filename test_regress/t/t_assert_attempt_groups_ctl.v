// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// $assertkill and $asserton on the clock edge of the assertions: an attempt in flight at the
// kill ends without a result, and the attempt on the tick of $asserton starts (IEEE 1800-2023
// 20.11), for attempts counted one by one as for the others

module t (
    input clk
);
  int cyc = 0;
  logic a = 0, c = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= cyc % 5 == 1;
    c <= cyc != 34;
  end
  always @(posedge clk) begin
    if (cyc == 30) $assertkill;
    if (cyc == 32) $asserton;
  end

  int p_plain = 0, f_plain = 0, p_delayed = 0, f_delayed = 0, p_goto = 0, f_goto = 0;
  assert property (@(posedge clk) a |-> ##8 c) p_plain++;
  else f_plain++;
  // The same property with its delay split, so of an antecedent of more than one tick
  assert property (@(posedge clk) a ##1 1 |-> ##7 c) p_delayed++;
  else f_delayed++;
  assert property (@(posedge clk) a [-> 1: 2] |-> ##7 c) p_goto++;
  else f_goto++;

  always @(posedge clk) begin
    if (cyc == 60) begin
      `checkd(f_plain, 0);
      `checkd(p_plain, 54);
      `checkd(p_delayed, p_plain);
      `checkd(f_delayed, 0);
      `checkd(p_goto, 34);
      `checkd(f_goto, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
