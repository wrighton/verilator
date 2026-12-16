// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

// Variables a bit of which is written by a blocking assignment in an always procedure under its
// own event control, and which nonblocking assignments from another process update in the same
// time step: whole, and bits below and above it, in every order. The nonblocking updates come
// last, in the NBA region (IEEE 1800-2023 4.9.3, 4.9.4), whatever the order of the nonblocking
// assignments. Also when another clocked procedure writes the variable by a blocking
// assignment, which does not stop the procedure from being kept (order_multi).
module t;
  order_bits u_bits ();
  order_multi u_multi ();

  initial begin
    wait (u_bits.done && u_multi.done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module order_bits;
  bit done = 0;  // Set when this case has passed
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
    `checkh(w0, 8'b00000100);
    `checkh(w1, 8'b00000000);
    `checkh(w2, 8'b00000000);
    `checkh(w3, 8'b01000000);
    `checkh(w4, 8'b00000000);
    `checkh(w5, 8'b00000100);
    `checkh(w6, 8'b01000100);
    `checkh(w7, 8'b01000100);
    done = 1;
  end
endmodule

module order_multi;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] a = 8'h11;
  logic [7:0] b = 8'h21;
  logic [7:0] d = 8'h22;
  logic [7:0] v;  // Also written by blocking clocked logic
  logic [7:0] w;  // Blocking clocked write of what an always_ff updates by NBA

  always @(a) v = a;
  always @(posedge clk) v = b;
  always @(negedge clk) v <= d;
  always @(posedge clk) w = a;
  always_ff @(posedge clk) w <= d;

  initial begin
    #STEP;
    a = 8'h4b;
    #STEP;
    `checkh(v, 8'h4b);
    clk = 1;
    #STEP;
    `checkh(v, 8'h21);
    `checkh(w, 8'h22);
    clk = 0;
    #STEP;
    `checkh(v, 8'h22);
    a = 8'h01;
    d = 8'h99;
    #STEP;
    `checkh(v, 8'h01);
    clk = 1;
    #STEP;
    `checkh(v, 8'h21);
    `checkh(w, 8'h99);
    done = 1;
  end
endmodule
