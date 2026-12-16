// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Generated: blocking writers of 'v' in procedures calling tasks and functions, one an 'always
// @*', and nonblocking writes overlapping some of them: reported as before, as BLKANDNBLK (the
// values it checks are those IEEE 1800-2023 gives, in every order it allows)
module top_c301_00018;
  logic [7:0] v = 8'h42;
  logic [7:0] h = 8'hf7;
  logic [0:0] clk = 1'h0;
  logic [15:0] b0 = 16'hb47;
  logic [15:0] b1 = 16'h4edb;
  logic [7:0] x1 = 8'hc;
  task bt0(input logic [0:0] x);
    v[0] = x ^ 1'h0 ^ h[0:0];
  endtask
  task automatic bt1(input logic [7:0] x);
    v = x ^ 8'h99;
  endtask
  function automatic void nf50(input logic [0:0] x);
    v[4] <= x ^ 1'h1;
  endfunction
  task automatic nt51(input logic [0:0] x);
    v[5] <= x ^ 1'h0;
  endtask
  always @(*) bt0(b0[0]);
  always @(x1, b1) bt1(b1[7:0]);
  logic [7:0] rc_0;
  assign rc_0 = v;
  logic [7:0] rb_0;
  always_comb rb_0 = v;
  logic [7:0] lw_0 = 8'h42;
  int wn_0 = 0;
  int sn_0 = 0;
  always @(v) begin
    lw_0 = v;
    wn_0 = wn_0 + 1;
  end
  initial begin
    #1000;
    $fatal(1, "timeout");
  end
  initial begin
    #1;
    if (v !== 8'h42) $fatal(1, "init v: got %b expected %b", v, 8'h42);
    if (rc_0 !== 8'h42) $fatal(1, "init rc_0: got %b expected %b", rc_0, 8'h42);
    if (rb_0 !== 8'h42) $fatal(1, "init rb_0: got %b expected %b", rb_0, 8'h42);
    if (lw_0 !== 8'h42) $fatal(1, "init lw_0: got %b expected %b", lw_0, 8'h42);
    // step 1 (model candidate 2, tags -)
    sn_0 = wn_0;
    #0;
    nf50(1'h0);
    b1 = 16'h6be4;
    nt51(1'h0);
    h = 8'h6d;
    #1;
    if (v !== 8'h5d) $fatal(1, "s1 v: got %b expected %b", v, 8'h5d);
    if (rc_0 !== 8'h5d) $fatal(1, "s1 rc_0: got %b expected %b", rc_0, 8'h5d);
    if (rb_0 !== 8'h5d) $fatal(1, "s1 rb_0: got %b expected %b", rb_0, 8'h5d);
    if (lw_0 !== 8'h5d) $fatal(1, "s1 lw_0: got %b expected %b", lw_0, 8'h5d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s1 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 2 (model candidate 0, tags -)
    sn_0 = wn_0;
    h = 8'h65;
    b1 = 16'hfddb;
    #1;
    if (v !== 8'h42) $fatal(1, "s2 v: got %b expected %b", v, 8'h42);
    if (rc_0 !== 8'h42) $fatal(1, "s2 rc_0: got %b expected %b", rc_0, 8'h42);
    if (rb_0 !== 8'h42) $fatal(1, "s2 rb_0: got %b expected %b", rb_0, 8'h42);
    if (lw_0 !== 8'h42) $fatal(1, "s2 lw_0: got %b expected %b", lw_0, 8'h42);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s2 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 3 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 = 16'h1293;
    #1;
    if (v !== 8'h42) $fatal(1, "s3 v: got %b expected %b", v, 8'h42);
    if (rc_0 !== 8'h42) $fatal(1, "s3 rc_0: got %b expected %b", rc_0, 8'h42);
    if (rb_0 !== 8'h42) $fatal(1, "s3 rb_0: got %b expected %b", rb_0, 8'h42);
    if (lw_0 !== 8'h42) $fatal(1, "s3 lw_0: got %b expected %b", lw_0, 8'h42);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s3 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    // step 4 (model candidate 0, tags -)
    sn_0 = wn_0;
    nt51(1'h1);
    b0 = 16'h3205;
    #1;
    if (v !== 8'h62) $fatal(1, "s4 v: got %b expected %b", v, 8'h62);
    if (rc_0 !== 8'h62) $fatal(1, "s4 rc_0: got %b expected %b", rc_0, 8'h62);
    if (rb_0 !== 8'h62) $fatal(1, "s4 rb_0: got %b expected %b", rb_0, 8'h62);
    if (lw_0 !== 8'h62) $fatal(1, "s4 lw_0: got %b expected %b", lw_0, 8'h62);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s4 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 5 (model candidate 0, tags -)
    sn_0 = wn_0;
    #0;
    b1 = 16'h3a36;
    #1;
    if (v !== 8'haf) $fatal(1, "s5 v: got %b expected %b", v, 8'haf);
    if (rc_0 !== 8'haf) $fatal(1, "s5 rc_0: got %b expected %b", rc_0, 8'haf);
    if (rb_0 !== 8'haf) $fatal(1, "s5 rb_0: got %b expected %b", rb_0, 8'haf);
    if (lw_0 !== 8'haf) $fatal(1, "s5 lw_0: got %b expected %b", lw_0, 8'haf);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s5 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 6 (model candidate 1, tags -)
    sn_0 = wn_0;
    b1 = 16'hfd0c;
    h = 8'ha4;
    #1;
    if (v !== 8'h95) $fatal(1, "s6 v: got %b expected %b", v, 8'h95);
    if (rc_0 !== 8'h95) $fatal(1, "s6 rc_0: got %b expected %b", rc_0, 8'h95);
    if (rb_0 !== 8'h95) $fatal(1, "s6 rb_0: got %b expected %b", rb_0, 8'h95);
    if (lw_0 !== 8'h95) $fatal(1, "s6 lw_0: got %b expected %b", lw_0, 8'h95);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s6 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 7 (model candidate 0, tags -)
    sn_0 = wn_0;
    clk = 1'b1;
    #1;
    if (v !== 8'h95) $fatal(1, "s7 v: got %b expected %b", v, 8'h95);
    if (rc_0 !== 8'h95) $fatal(1, "s7 rc_0: got %b expected %b", rc_0, 8'h95);
    if (rb_0 !== 8'h95) $fatal(1, "s7 rb_0: got %b expected %b", rb_0, 8'h95);
    if (lw_0 !== 8'h95) $fatal(1, "s7 lw_0: got %b expected %b", lw_0, 8'h95);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s7 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    $finish;
  end
endmodule
