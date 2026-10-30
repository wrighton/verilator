// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
  input clk,
  input rst_n
);
  logic a, b, x;

  default clocking @(posedge clk);
  endclocking

  // No clock is inferred, so default clocking applies (IEEE 1800-2023 16.16)
  always @(posedge clk) begin
    x <= clk;
    assert property (a |-> b);
    assert property (a |-> ##1 b);
  end
  // A clock is only inferred from a single event, a restriction of this implementation
  always @(posedge clk or negedge rst_n) begin
    x <= rst_n;
    assert property (a |-> b);
    assert property (a |-> ##1 b);
  end
  // No clock is inferred with a blocking timing control (IEEE 1800-2023 16.14.6 a))
  always @(posedge clk) begin
    #1;
    assert property (a |-> ##1 b);
  end

  sub u_sub (.clk);

endmodule

// Default clocking with another clock than the procedures'
module sub (
  input clk
);
  logic a, b, en;

  default clocking @(negedge clk);
  endclocking

  // No clock is inferred with a blocking timing control or another event control
  // (IEEE 1800-2023 16.14.6 a), b))
  always @(posedge clk) begin
    #1;
    assert property (a |-> ##1 b);
  end
  always @(posedge clk) begin
    wait (en);
    assert property (a |=> b);
  end
  always @(posedge clk) begin
    @(negedge clk);
    assert property (a |-> ##1 b);
  end

endmodule
