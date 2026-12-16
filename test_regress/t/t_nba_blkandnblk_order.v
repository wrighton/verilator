// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables a bit of which is written by a blocking assignment in an always procedure under its
// own event control, and which nonblocking
// assignments from another process update in the same time step: whole, and bits below and
// above it, in every order. The nonblocking updates come last, in the NBA region (IEEE
// 1800-2023 4.9.3, 4.9.4), whatever the order of the nonblocking assignments.
module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic [7:0] w0 = 0;
  logic [7:0] w1 = 0;
  logic [7:0] w2 = 0;
  logic [7:0] w3 = 0;
  logic [7:0] w4 = 0;
  logic [7:0] w5 = 0;
  logic [7:0] w6 = 0;
  logic [7:0] w7 = 0;

  always @(a) w0[5] = a;
  always @(a) w1[5] = a;
  always @(a) w2[5] = a;
  always @(a) w3[5] = a;
  always @(a) w4[5] = a;
  always @(a) w5[5] = a;
  always @(a) w6[5] = a;
  always @(a) w7[5] = a;

  initial begin
    #STEP;
    a = 1;
    clk = 1;  // Blocking writes in the active region
    // Nonblocking updates later in the same time step
    w0 <= 8'h00;
    w0[2] <= 1'b1;
    w1[2] <= 1'b1;
    w1 <= 8'h00;
    w2[2] <= 1'b1;
    w2[6] <= 1'b1;
    w2 <= 8'h00;
    w3[2] <= 1'b1;
    w3 <= 8'h00;
    w3[6] <= 1'b1;
    w4[6] <= 1'b1;
    w4[2] <= 1'b1;
    w4 <= 8'h00;
    w5[6] <= 1'b1;
    w5 <= 8'h00;
    w5[2] <= 1'b1;
    w6 <= 8'h00;
    w6[2] <= 1'b1;
    w6[6] <= 1'b1;
    w7 <= 8'h00;
    w7[6] <= 1'b1;
    w7[2] <= 1'b1;
    #STEP;
    if (w0 !== 8'b00000100) $fatal(1, "w0: got %b, expected %b", w0, 8'b00000100);
    if (w1 !== 8'b00000000) $fatal(1, "w1: got %b, expected %b", w1, 8'b00000000);
    if (w2 !== 8'b00000000) $fatal(1, "w2: got %b, expected %b", w2, 8'b00000000);
    if (w3 !== 8'b01000000) $fatal(1, "w3: got %b, expected %b", w3, 8'b01000000);
    if (w4 !== 8'b00000000) $fatal(1, "w4: got %b, expected %b", w4, 8'b00000000);
    if (w5 !== 8'b00000100) $fatal(1, "w5: got %b, expected %b", w5, 8'b00000100);
    if (w6 !== 8'b01000100) $fatal(1, "w6: got %b, expected %b", w6, 8'b01000100);
    if (w7 !== 8'b01000100) $fatal(1, "w7: got %b, expected %b", w7, 8'b01000100);
    $info("PASSED");
  end
endmodule
