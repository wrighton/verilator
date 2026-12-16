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

// Variables a bit of which is written by a blocking assignment in clocked logic, and which nonblocking
// assignments from another process update in the same time step: whole, and bits below and
// above it, in every order. The nonblocking updates come last, in the NBA region (IEEE
// 1800-2023 4.9.3, 4.9.4), whatever the order of the nonblocking assignments. Also when the
// procedure reads a continuous function of the variable (clk_cycle).
module t;
  clk_bits u_bits ();
  clk_cycle u_cycle ();

  initial begin
    wait (u_bits.done && u_cycle.done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module clk_bits;
  bit done = 0;  // Set when this case has passed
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
    `checkh(q0, 8'b00000100);
    `checkh(q1, 8'b00000000);
    `checkh(q2, 8'b00000000);
    `checkh(q3, 8'b01000000);
    `checkh(q4, 8'b00000000);
    `checkh(q5, 8'b00000100);
    `checkh(q6, 8'b01000100);
    `checkh(q7, 8'b01000100);
    done = 1;
  end
endmodule

module clk_cycle;
  bit done = 0;  // Set when this case has passed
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
    `checkh(v, 8'h36);
    `checkh(w, 8'h37);
    `checkh(z, 8'h01);
    clk = 0;
    #STEP;
    d = 8'h40;
    clk = 1;
    #STEP;
    `checkh(v, 8'h40);
    `checkh(w, 8'h41);
    `checkh(z, 8'h37);
    done = 1;
  end
endmodule
