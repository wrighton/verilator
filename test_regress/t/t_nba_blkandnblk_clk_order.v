// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables a bit of which is written by a blocking assignment in clocked logic, and which nonblocking
// assignments from another process update in the same time step: whole, and bits below and
// above it, in every order. The nonblocking updates come last, in the NBA region (IEEE
// 1800-2023 4.9.3, 4.9.4), whatever the order of the nonblocking assignments. Also when the
// procedure reads a continuous function of the variable (clk_cycle).
module t;
  clk_bits u_bits ();
  clk_cycle u_cycle ();
endmodule

module clk_bits;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic [7:0] q0 = 0;
  logic [7:0] q1 = 0;
  logic [7:0] q2 = 0;
  logic [7:0] q3 = 0;
  logic [7:0] q4 = 0;
  logic [7:0] q5 = 0;
  logic [7:0] q6 = 0;
  logic [7:0] q7 = 0;

  always @(posedge clk) q0[5] = a;
  always @(posedge clk) q1[5] = a;
  always @(posedge clk) q2[5] = a;
  always @(posedge clk) q3[5] = a;
  always @(posedge clk) q4[5] = a;
  always @(posedge clk) q5[5] = a;
  always @(posedge clk) q6[5] = a;
  always @(posedge clk) q7[5] = a;

  initial begin
    #STEP;
    a = 1;
    clk = 1;  // Blocking writes in the active region
    // Nonblocking updates later in the same time step
    q0 <= 8'h00;
    q0[2] <= 1'b1;
    q1[2] <= 1'b1;
    q1 <= 8'h00;
    q2[2] <= 1'b1;
    q2[6] <= 1'b1;
    q2 <= 8'h00;
    q3[2] <= 1'b1;
    q3 <= 8'h00;
    q3[6] <= 1'b1;
    q4[6] <= 1'b1;
    q4[2] <= 1'b1;
    q4 <= 8'h00;
    q5[6] <= 1'b1;
    q5 <= 8'h00;
    q5[2] <= 1'b1;
    q6 <= 8'h00;
    q6[2] <= 1'b1;
    q6[6] <= 1'b1;
    q7 <= 8'h00;
    q7[6] <= 1'b1;
    q7[2] <= 1'b1;
    #STEP;
    if (q0 !== 8'b00000100) $fatal(1, "q0: got %b, expected %b", q0, 8'b00000100);
    if (q1 !== 8'b00000000) $fatal(1, "q1: got %b, expected %b", q1, 8'b00000000);
    if (q2 !== 8'b00000000) $fatal(1, "q2: got %b, expected %b", q2, 8'b00000000);
    if (q3 !== 8'b01000000) $fatal(1, "q3: got %b, expected %b", q3, 8'b01000000);
    if (q4 !== 8'b00000000) $fatal(1, "q4: got %b, expected %b", q4, 8'b00000000);
    if (q5 !== 8'b00000100) $fatal(1, "q5: got %b, expected %b", q5, 8'b00000100);
    if (q6 !== 8'b01000100) $fatal(1, "q6: got %b, expected %b", q6, 8'b01000100);
    if (q7 !== 8'b01000100) $fatal(1, "q7: got %b, expected %b", q7, 8'b01000100);
    $info("PASSED");
  end
endmodule

module clk_cycle;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] d = 8'h22;
  logic [7:0] v = 0;
  wire [7:0] w = v + 8'd1;
  logic [7:0] z;

  always @(posedge clk) begin
    z = w;
    v = w;
  end
  always @(posedge clk) v <= d;

  initial begin
    #STEP;
    d = 8'h36;
    clk = 1;  // Blocking z = 1, v = 1, then the nonblocking v = 36
    #STEP;
    if (v !== 8'h36 || w !== 8'h37 || z !== 8'h01) $fatal(1, "1: v=%h w=%h z=%h", v, w, z);
    clk = 0;
    #STEP;
    d = 8'h40;
    clk = 1;
    #STEP;
    if (v !== 8'h40 || w !== 8'h41 || z !== 8'h37) $fatal(1, "2: v=%h w=%h z=%h", v, w, z);
    $info("PASSED");
  end
endmodule
