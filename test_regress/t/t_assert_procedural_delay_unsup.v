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

  // An attempt starts only when the procedure reaches the assertion (IEEE 1800-2023 16.14.6)
  always @(posedge clk) begin
    if (en) assert property (a |-> ##1 b);
  end
  always @(posedge clk) begin
    if (en) assert property (a |=> b);
  end
  always @(posedge clk) begin
    for (int i = 0; i < 2; i++) assert property (a [-> 2] |-> b);
  end
  always @(posedge clk) begin
    for (int i = 0; i < 2; i++) assert property (a |-> ##1 b);
  end
  always @(posedge clk) begin
    case (en)
      1'b1: assert property (a ##1 b);
      default: ;
    endcase
  end

  // The procedure runs on events other than the clock
  always @(posedge clk or negedge rst_n) begin
    x <= rst_n;
    assert property (a |-> ##1 b);
  end

  // No clock is inferred: no edge event, or the edge variable is used in the body
  always @(a) begin
    assert property (a |-> ##1 b);
  end
  always @(posedge clk) begin
    x <= clk;
    assert property (a |-> ##1 b);
  end
  always_comb begin
    assert property (a |-> ##1 b);
  end

  // No clock is inferred with a blocking timing control or another event control
  always @(posedge clk) begin
    #1;
    assert property (a |-> ##1 b);
  end
  always @(posedge clk) begin
    wait (en);
    assert property (a |-> ##1 b);
  end
  always @(posedge clk) begin
    @(negedge clk);
    assert property (a |-> ##1 b);
  end
  task automatic wait_one();
    #1;
  endtask
  always @(posedge clk) begin
    wait_one();
    assert property (a |-> ##1 b);
  end
  always @(posedge clk) begin
    fork
      #1;
    join
    assert property (a |-> ##1 b);
  end
  // Through mutually recursive tasks, in either order of the procedures
  task automatic block_a(int n);
    if (n > 0) block_b(n - 1);
    #1;
  endtask
  task automatic block_b(int n);
    if (n > 0) block_a(n - 1);
  endtask
  always @(posedge clk) begin
    block_a(0);
    assert property (a |-> ##1 b);
  end
  always @(posedge clk) begin
    block_b(1);
    assert property (a |-> ##1 b);
  end

  // An explicit clock is not replaced by the clock of the procedure
  always @(posedge clk) begin
    assert property (@(negedge clk) a |-> ##1 b);
  end

endmodule
