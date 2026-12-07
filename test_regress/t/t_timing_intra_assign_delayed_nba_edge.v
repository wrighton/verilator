// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ns

// Updates of nonblocking assignments with intra-assignment delays, with the clock driven from C++:
// one with a zero delay, executed by logic the clock triggers when another update is due, is
// performed after that update, in the order the assignments executed (IEEE 1800-2023 4.6,
// 10.4.2), as without a delay (IEEE 1800-2023 4.9.4); updates still pending when the model is
// deleted without $finish are freed with it

module t (
    input logic clk
);
  int qz = 0;
  initial #1 qz <= #9 1;
  initial @(posedge clk) qz <= #0 2;

  // Also where a task called in the Reactive region too keeps the update a process
  class UpdCls;
    int q = 0;
    int ql = 0;
    task upd0();
      q <= #0 2;
    endtask
    task updLate();
      ql <= #100 1;
    endtask
  endclass
  UpdCls c_mix = new;
  assert property (@(negedge clk) 1) begin
    c_mix.upd0();
    c_mix.updLate();
  end
  initial #1 c_mix.q <= #9 1;
  initial @(posedge clk) c_mix.upd0();

  int ql = 0;
  initial begin
    #11;
    `checkd(qz, 2);
    `checkd(c_mix.q, 2);
    ql <= #100 1;
    c_mix.updLate();
    $write("*-* All Finished *-*\n");
  end
endmodule
