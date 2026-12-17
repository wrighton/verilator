// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  bit clk;
  int which;
  int x;
  int y;

  initial begin
    if (!$value$plusargs("W=%d", which)) which = 0;
    #1 clk = 1;
    #1 $write("Not stopped\n");
    $finish;
  end

  // Each process stops in its own run
  task automatic stop_if(int process);
    if (which == process) $stop;
  endtask

  always @(posedge clk) begin
    x = 1;
    stop_if(0);
  end

  always @(posedge clk) begin
    y = 2;
    stop_if(1);
  end

endmodule
