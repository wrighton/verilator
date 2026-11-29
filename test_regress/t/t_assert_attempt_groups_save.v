// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Attempts in flight of properties told apart attempt by attempt are saved and restored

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
  end

  int passes = 0, fails = 0, noncons_passes = 0, noncons_fails = 0;
  assert property (@(posedge clk) a [-> 1: 2] ##2 b |-> c) ++passes;
  else ++fails;
  assert property (@(posedge clk) a [= 2] ##1 b |-> c) ++noncons_passes;
  else ++noncons_fails;
  // Of a property 'or' of operands, with the tags of operands decided
  int operand_passes = 0, operand_fails = 0;
  assert property (@(posedge clk) (c |-> (a ##[1:2] b)) or (not (b ##1 c))) ++operand_passes;
  else ++operand_fails;

  always @(posedge clk) begin
    if (cyc == 1 && $test$plusargs("save_restore")) begin
      // The restored model runs from the restore, not from time 0
      $write("%%Error: didn't really restore\n");
      $stop;
    end
    if (cyc == 80) begin
      `checkd(passes, 48);
      `checkd(fails, 23);
      `checkd(noncons_passes, 32);
      `checkd(noncons_fails, 39);
      `checkd(operand_passes, 58);
      `checkd(operand_fails, 22);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
