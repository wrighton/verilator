// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A force and release in combinational logic of a variable a flop updates by a nonblocking
// assignment: both are procedural continuous assignments, not blocking ones (IEEE 1800-2023
// 10.6.2). The forced value holds until the release, which the variable keeps until its next
// update, after which the flop counts on from it. Forcing a select of a variable is a Verilator
// extension.
module d (
    input logic clk
);
  logic [3:0] q = 0;
  logic [7:0] r = 0;
  always_ff @(posedge clk) begin
    q <= q + 4'd1;
    r <= r + 8'h11;
  end
endmodule

module t;
  logic clk = 0;
  bit force_q = 0;
  bit force_r = 0;
  logic [3:0] q_val = 4'h9;
  logic [3:0] r_val = 4'h7;
  d u (.clk(clk));

  always @(*) begin
    if (force_q) force u.q = q_val;
    else release u.q;
  end
  always @(*) begin
    if (force_r) force u.r[3:0] = r_val;
    else release u.r[3:0];
  end

  task automatic tick;
    #1 clk = 1;
    #1 clk = 0;
  endtask

  initial begin
    repeat (3) tick();
    `checkh(u.q, 4'h3);
    `checkh(u.r, 8'h33);
    force_q = 1;
    force_r = 1;
    #1;
    `checkh(u.q, 4'h9);
    `checkh(u.r, 8'h37);
    // Forced, the flop's updates do not show in the forced bits
    tick();
    `checkh(u.q, 4'h9);
    `checkh(u.r, 8'h47);
    tick();
    `checkh(u.q, 4'h9);
    `checkh(u.r, 8'h57);
    // Released, the variable keeps the forced value until the flop updates it
    force_q = 0;
    force_r = 0;
    #1;
    `checkh(u.q, 4'h9);
    `checkh(u.r, 8'h57);
    tick();
    `checkh(u.q, 4'ha);
    `checkh(u.r, 8'h68);
    tick();
    `checkh(u.q, 4'hb);
    `checkh(u.r, 8'h79);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
