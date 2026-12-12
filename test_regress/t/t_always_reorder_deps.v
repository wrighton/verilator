// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Statements of a block reading variables written by earlier statements of the block, by blocking
// and by nonblocking assignments, between independent statements, keep their results
module t;
  localparam realtime PERIOD = 10;
  bit clk = 1;
  always #(PERIOD / 2) clk = ~clk;

  int cyc = 0;
  logic [30:0] b, c;
  logic [30:0] d = 0, a, e, q = 0, r = 0, s;
  always @(posedge clk) begin
    d = b + d;
    d = d ^ 31'h5;
    a = c;
    d = d * 31'h3;
    q <= d;
    e = a + 31'h1;
    s = q;
    r <= q + e;
    d = d - s;
  end

  // Nonblocking assignments alternating between two variables, each reading the other, keep
  // their results
  logic [30:0] n_in = 31'h2468_1357;
  logic [30:0] n_x = 0, n_y = 0;
  always @(posedge clk) begin
    n_x <= n_y + n_in;
    n_y <= n_x ^ n_in;
    n_x <= (n_y << 1) ^ n_in;
    n_y <= n_x - n_in;
  end
  logic [30:0] n_x_exp = 0, n_y_exp = 0;
  bit n_check = 1'b0;
  always @(negedge clk) begin
    if (n_check) begin
      `checkh(n_x, n_x_exp);
      `checkh(n_y, n_y_exp);
    end
    n_check = 1'b1;
    n_in = n_in * 31'd3 + 31'd11;
    {n_x_exp, n_y_exp} = {(n_y_exp << 1) ^ n_in, n_x_exp - n_in};
  end

  // A nonblocking assignment in a branch, read by an alternating one, beside a nonblocking
  // assignment whose variable only a later one reads, keep their results
  logic [30:0] o_in = 31'h1111_2223;
  logic [30:0] o_y = 0, o_z = 0, o_w = 0, o_v = 0;
  always @(posedge clk) begin
    o_y <= o_z ^ 31'h3;
    if (o_in[0]) begin
      o_z <= o_y + 31'h5;
      o_w <= o_in ^ 31'h7;
    end
    o_v <= o_w ^ 31'h9;
  end
  logic [30:0] o_y_exp = 0, o_z_exp = 0, o_w_exp = 0, o_v_exp = 0;
  bit o_check = 1'b0;
  always @(negedge clk) begin
    if (o_check) begin
      `checkh(o_y, o_y_exp);
      `checkh(o_z, o_z_exp);
      `checkh(o_w, o_w_exp);
      `checkh(o_v, o_v_exp);
    end
    o_check = 1'b1;
    o_in = o_in * 31'd5 + 31'd1;
    if (o_in[0]) begin
      {o_y_exp, o_z_exp, o_w_exp, o_v_exp} = {
        o_z_exp ^ 31'h3, o_y_exp + 31'h5, o_in ^ 31'h7, o_w_exp ^ 31'h9
      };
    end
    else begin
      {o_y_exp, o_v_exp} = {o_z_exp ^ 31'h3, o_w_exp ^ 31'h9};
    end
  end

  logic [30:0] d_exp = 0, q_exp = 0, r_exp = 0;
  always @(negedge clk) begin
    if (cyc > 0) begin
      `checkh(d, d_exp);
      `checkh(q, q_exp);
      `checkh(r, r_exp);
      `checkh(a, c);
      `checkh(e, c + 31'h1);
    end
    // Inputs for the next rising edge, and the values expected after it
    b = 31'h1234_5679 * 31'(cyc + 1);
    c = 31'h0abc_def1 ^ 31'(cyc * 7);
    r_exp = q_exp + c + 31'h1;
    begin
      logic [30:0] q_old;
      q_old = q_exp;
      q_exp = ((b + d_exp) ^ 31'h5) * 31'h3;
      d_exp = q_exp - q_old;
    end
    ++cyc;
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
