// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define C10 c || c || c || c || c || c || c || c || c || c
`define E2(x) ((x) or (x))
`define E1024 `E2(`E2(`E2(`E2(`E2(`E2(`E2(`E2(`E2(`E2(s_eventually b))))))))))
// verilog_format: on

// An s_eventually whose outcome the property does not depend on: under an abort whose condition
// is constant, as an accept_on of 1 passes each attempt on its first tick, and a property if of
// 0 each vacuously (IEEE 1800-2023 16.12.14), also beside a large expression, many of them, and
// one in the operand of another, beside a constant 1, each attempt passing on its first tick
module t (
    input clk
);
  int cyc = 0;
  logic b = 0, c = 0, r = 0;
  int ticks = 0;
  int passes[5];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    ++ticks;
  end
  assert property (@(posedge clk) sync_accept_on (1'b1) (s_eventually b)) ++passes[0];
  else `stop;
  assert property (@(posedge clk) if (1'b0) sync_reject_on (r) (s_eventually b)) ++passes[1];
  else `stop;
  assert property (@(posedge clk)
      (s_eventually b) or (1'b1 || `C10 || `C10 || `C10 || `C10 || `C10 || `C10 || `C10 || `C10
                           || `C10 || `C10 || `C10 || `C10 || `C10 || `C10))
    ++passes[2];
  else `stop;
  assert property (@(posedge clk) `E1024 or 1'b1) ++passes[3];
  else `stop;
  assert property (@(posedge clk) (s_eventually (s_eventually b)) or 1'b1) ++passes[4];
  else `stop;
  always @(negedge clk) begin
    if (cyc == 10) begin
      `checkd(passes[0], ticks);
      `checkd(passes[1], ticks);
      `checkd(passes[2], ticks);
      `checkd(passes[3], ticks);
      `checkd(passes[4], ticks);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
