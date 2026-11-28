// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
  input clk,
  input rst_n
);
  logic a, b, en, x;

  // An attempt starts at the next tick of the clocking event after the procedure reaches the
  // assertion (IEEE 1800-2023 16.14.6)
  always @(posedge clk) begin
    assert property (@(negedge clk) a |-> ##1 b);
  end

  // The procedure also runs on another event
  always @(posedge clk or negedge rst_n) begin
    x <= rst_n;
    assert property (@(posedge clk) a |-> ##1 b);
  end

  // An attempt starts only when the procedure reaches the assertion
  always @(posedge clk) begin
    if (en) assert property (@(posedge clk) a |-> ##1 b);
  end
  always @(posedge clk) begin
    for (int i = 0; i < 2; i++) assert property (@(posedge clk) a |=> b);
  end

  // After a blocking timing control, an attempt starts on the next tick of the clocking event
  always @(posedge clk) begin
    #1;
    assert property (@(posedge clk) a |-> b);
  end
  // A whole property always, whose attempts the procedure's clock does not count
  always @(posedge clk) begin
    assert property (@(posedge clk) always b);
  end
  // Also through mutually recursive tasks, in either order of the procedures
  task automatic block_a(int n);
    if (n > 0) block_b(n - 1);
    #1;
  endtask
  task automatic block_b(int n);
    if (n > 0) block_a(n - 1);
  endtask
  always @(posedge clk) begin
    block_a(0);
    assert property (@(posedge clk) a |-> b);
  end
  always @(posedge clk) begin
    block_b(1);
    assert property (@(posedge clk) a |-> b);
  end

endmodule
