// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Generated: two blocking writers of overlapping bits of 'v' in different procedures, and
// nonblocking writes overlapping only one of them: reported as before, as BLKANDNBLK (the
// values each checks are those IEEE 1800-2023 gives, in every order it allows)
module t;
  gen_disjoint32 u_disjoint32 ();
  gen_star8 u_star8 ();
endmodule

module gen_disjoint32;
  logic [31:0] v = 32'h70b7c13d;
  logic [0:0] clk = 1'h0;
  logic [31:0] b0 = 32'h4737bc6b;
  logic [31:0] b1 = 32'h6815e1e4;
  logic [7:0] x1 = 8'h4f;
  always @(b0) begin
    v[10:8] = (b0[2:0] ^ 3'h2);
    v[31:11] = (b0[20:0] ^ 21'h19aa93);
  end
  always @(x1 or b1) v[31:24] = (b1[7:0] ^ 8'h94);
  logic [31:0] rc_0;
  assign rc_0 = v;
  logic [31:0] rb_0;
  always_comb rb_0 = v;
  logic [31:0] lw_0 = 32'h70b7c13d;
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
    if (v !== 32'h70b7c13d) $fatal(1, "init v: got %b expected %b", v, 32'h70b7c13d);
    if (rc_0 !== 32'h70b7c13d) $fatal(1, "init rc_0: got %b expected %b", rc_0, 32'h70b7c13d);
    if (rb_0 !== 32'h70b7c13d) $fatal(1, "init rb_0: got %b expected %b", rb_0, 32'h70b7c13d);
    if (lw_0 !== 32'h70b7c13d) $fatal(1, "init lw_0: got %b expected %b", lw_0, 32'h70b7c13d);
    // step 1 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 <= 32'hb4766dc5;
    b1 = 32'h3e77d635;
    b0 = 32'h97cea3fd;
    clk = 1'b1;
    #1;
    if (v !== 32'h7e3ab73d) $fatal(1, "s1 v: got %b expected %b", v, 32'h7e3ab73d);
    if (rc_0 !== 32'h7e3ab73d) $fatal(1, "s1 rc_0: got %b expected %b", rc_0, 32'h7e3ab73d);
    if (rb_0 !== 32'h7e3ab73d) $fatal(1, "s1 rb_0: got %b expected %b", rb_0, 32'h7e3ab73d);
    if (lw_0 !== 32'h7e3ab73d) $fatal(1, "s1 lw_0: got %b expected %b", lw_0, 32'h7e3ab73d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s1 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 2 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 = 32'h9dc65705;
    clk = 1'b0;
    b1 = 32'h3e77d635;
    #1;
    if (v !== 32'hffecb73d) $fatal(1, "s2 v: got %b expected %b", v, 32'hffecb73d);
    if (rc_0 !== 32'hffecb73d) $fatal(1, "s2 rc_0: got %b expected %b", rc_0, 32'hffecb73d);
    if (rb_0 !== 32'hffecb73d) $fatal(1, "s2 rb_0: got %b expected %b", rb_0, 32'hffecb73d);
    if (lw_0 !== 32'hffecb73d) $fatal(1, "s2 lw_0: got %b expected %b", lw_0, 32'hffecb73d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s2 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 3 (model candidate 0, tags -)
    sn_0 = wn_0;
    b1 <= 32'hc9711624;
    x1 = 8'h2c;
    b1 = 32'h3e77d635;
    clk = 1'b1;
    b0 = 32'h5088ebd5;
    #1;
    if (v !== 32'hb00a373d) $fatal(1, "s3 v: got %b expected %b", v, 32'hb00a373d);
    if (rc_0 !== 32'hb00a373d) $fatal(1, "s3 rc_0: got %b expected %b", rc_0, 32'hb00a373d);
    if (rb_0 !== 32'hb00a373d) $fatal(1, "s3 rb_0: got %b expected %b", rb_0, 32'hb00a373d);
    if (lw_0 !== 32'hb00a373d) $fatal(1, "s3 lw_0: got %b expected %b", lw_0, 32'hb00a373d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s3 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 4 (model candidate 0, tags -)
    sn_0 = wn_0;
    v[20] <= 1'h0;
    b0 = 32'h5088ebd5;
    b0 <= 32'hd496e28f;
    clk = 1'b0;
    #1;
    if (v !== 32'h7a40e53d) $fatal(1, "s4 v: got %b expected %b", v, 32'h7a40e53d);
    if (rc_0 !== 32'h7a40e53d) $fatal(1, "s4 rc_0: got %b expected %b", rc_0, 32'h7a40e53d);
    if (rb_0 !== 32'h7a40e53d) $fatal(1, "s4 rb_0: got %b expected %b", rb_0, 32'h7a40e53d);
    if (lw_0 !== 32'h7a40e53d) $fatal(1, "s4 lw_0: got %b expected %b", lw_0, 32'h7a40e53d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s4 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 5 (model candidate 1, tags -)
    sn_0 = wn_0;
    b0 = 32'h6d922563;
    b1 = 32'hd08bd347;
    b1 <= 32'hfe1ff4ae;
    #0;
    #1;
    if (v !== 32'h3a7f813d) $fatal(1, "s5 v: got %b expected %b", v, 32'h3a7f813d);
    if (rc_0 !== 32'h3a7f813d) $fatal(1, "s5 rc_0: got %b expected %b", rc_0, 32'h3a7f813d);
    if (rb_0 !== 32'h3a7f813d) $fatal(1, "s5 rb_0: got %b expected %b", rb_0, 32'h3a7f813d);
    if (lw_0 !== 32'h3a7f813d) $fatal(1, "s5 lw_0: got %b expected %b", lw_0, 32'h3a7f813d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s5 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 6 (model candidate 0, tags D1)
    sn_0 = wn_0;
    b0 <= 32'h1824b370;
    b0 = 32'hccef9a01;
    v[19:15] <= 5'h7;
    #0;
    b1 = 32'h932c8fdb;
    #1;
    if (v !== 32'he8cf1a3d) $fatal(1, "s6 v: got %b expected %b", v, 32'he8cf1a3d);
    if (rc_0 !== 32'he8cf1a3d) $fatal(1, "s6 rc_0: got %b expected %b", rc_0, 32'he8cf1a3d);
    if (rb_0 !== 32'he8cf1a3d) $fatal(1, "s6 rb_0: got %b expected %b", rb_0, 32'he8cf1a3d);
    if (lw_0 !== 32'he8cf1a3d) $fatal(1, "s6 lw_0: got %b expected %b", lw_0, 32'he8cf1a3d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s6 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 7 (model candidate 2, tags -)
    sn_0 = wn_0;
    b0 = 32'h64b2f78f;
    clk = 1'b1;
    #1;
    if (v !== 32'h5ae8e53d) $fatal(1, "s7 v: got %b expected %b", v, 32'h5ae8e53d);
    if (rc_0 !== 32'h5ae8e53d) $fatal(1, "s7 rc_0: got %b expected %b", rc_0, 32'h5ae8e53d);
    if (rb_0 !== 32'h5ae8e53d) $fatal(1, "s7 rb_0: got %b expected %b", rb_0, 32'h5ae8e53d);
    if (lw_0 !== 32'h5ae8e53d) $fatal(1, "s7 lw_0: got %b expected %b", lw_0, 32'h5ae8e53d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s7 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 8 (model candidate 1, tags -)
    sn_0 = wn_0;
    b0 = 32'he962091f;
    x1 = 8'h62;
    b1 <= 32'h1d22e9f7;
    b1 = 32'hb4537f87;
    #1;
    if (v !== 32'h631c653d) $fatal(1, "s8 v: got %b expected %b", v, 32'h631c653d);
    if (rc_0 !== 32'h631c653d) $fatal(1, "s8 rc_0: got %b expected %b", rc_0, 32'h631c653d);
    if (rb_0 !== 32'h631c653d) $fatal(1, "s8 rb_0: got %b expected %b", rb_0, 32'h631c653d);
    if (lw_0 !== 32'h631c653d) $fatal(1, "s8 lw_0: got %b expected %b", lw_0, 32'h631c653d);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s8 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    $finish;
  end
endmodule

module gen_star8;
  logic [7:0] v = 8'hc3;
  logic [0:0] clk = 1'h0;
  logic [15:0] b0 = 16'h6019;
  logic [15:0] b1 = 16'h821b;
  always @(b0) begin
    v[1:0] = (b0[1:0] ^ 2'h2);
    v[7:2] = (b0[5:0] ^ 6'h29);
  end
  always @(*) v[7:2] = (b1[5:0] ^ 6'h2b);
  logic [7:0] rc_0;
  assign rc_0 = v;
  logic [7:0] rb_0;
  always_comb rb_0 = v;
  logic [7:0] lw_0 = 8'hc3;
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
    if (v !== 8'hc3) $fatal(1, "init v: got %b expected %b", v, 8'hc3);
    if (rc_0 !== 8'hc3) $fatal(1, "init rc_0: got %b expected %b", rc_0, 8'hc3);
    if (rb_0 !== 8'hc3) $fatal(1, "init rb_0: got %b expected %b", rb_0, 8'hc3);
    if (lw_0 !== 8'hc3) $fatal(1, "init lw_0: got %b expected %b", lw_0, 8'hc3);
    // step 1 (model candidate 1, tags -)
    sn_0 = wn_0;
    v[1] <= 1'h1;
    v[1] <= 1'h0;
    b1 = 16'h2d5d;
    #1;
    if (v !== 8'hd9) $fatal(1, "s1 v: got %b expected %b", v, 8'hd9);
    if (rc_0 !== 8'hd9) $fatal(1, "s1 rc_0: got %b expected %b", rc_0, 8'hd9);
    if (rb_0 !== 8'hd9) $fatal(1, "s1 rb_0: got %b expected %b", rb_0, 8'hd9);
    if (lw_0 !== 8'hd9) $fatal(1, "s1 lw_0: got %b expected %b", lw_0, 8'hd9);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s1 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 2 (model candidate 1, tags -)
    sn_0 = wn_0;
    v[1] <= 1'h0;
    b1 = 16'hdf50;
    #0;
    clk = 1'b1;
    #1;
    if (v !== 8'hed) $fatal(1, "s2 v: got %b expected %b", v, 8'hed);
    if (rc_0 !== 8'hed) $fatal(1, "s2 rc_0: got %b expected %b", rc_0, 8'hed);
    if (rb_0 !== 8'hed) $fatal(1, "s2 rb_0: got %b expected %b", rb_0, 8'hed);
    if (lw_0 !== 8'hed) $fatal(1, "s2 lw_0: got %b expected %b", lw_0, 8'hed);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s2 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 3 (model candidate 0, tags -)
    sn_0 = wn_0;
    clk = 1'b0;
    b1 <= 16'hdfd5;
    b1 = 16'h4270;
    #1;
    if (v !== 8'hf9) $fatal(1, "s3 v: got %b expected %b", v, 8'hf9);
    if (rc_0 !== 8'hf9) $fatal(1, "s3 rc_0: got %b expected %b", rc_0, 8'hf9);
    if (rb_0 !== 8'hf9) $fatal(1, "s3 rb_0: got %b expected %b", rb_0, 8'hf9);
    if (lw_0 !== 8'hf9) $fatal(1, "s3 lw_0: got %b expected %b", lw_0, 8'hf9);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s3 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 4 (model candidate 0, tags -)
    sn_0 = wn_0;
    v[1] <= 1'h1;
    v[0] <= 1'h1;
    b1 = 16'hdf30;
    clk = 1'b1;
    #1;
    if (v !== 8'h6f) $fatal(1, "s4 v: got %b expected %b", v, 8'h6f);
    if (rc_0 !== 8'h6f) $fatal(1, "s4 rc_0: got %b expected %b", rc_0, 8'h6f);
    if (rb_0 !== 8'h6f) $fatal(1, "s4 rb_0: got %b expected %b", rb_0, 8'h6f);
    if (lw_0 !== 8'h6f) $fatal(1, "s4 lw_0: got %b expected %b", lw_0, 8'h6f);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s4 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 5 (model candidate 1, tags -)
    sn_0 = wn_0;
    clk = 1'b0;
    v[1] <= 1'h0;
    b1 <= 16'h11d4;
    b1 = 16'h2df0;
    b0 = 16'h5605;
    v[1:0] <= 2'h0;
    #0;
    #1;
    if (v !== 8'hfc) $fatal(1, "s5 v: got %b expected %b", v, 8'hfc);
    if (rc_0 !== 8'hfc) $fatal(1, "s5 rc_0: got %b expected %b", rc_0, 8'hfc);
    if (rb_0 !== 8'hfc) $fatal(1, "s5 rb_0: got %b expected %b", rb_0, 8'hfc);
    if (lw_0 !== 8'hfc) $fatal(1, "s5 lw_0: got %b expected %b", lw_0, 8'hfc);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s5 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 6 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 <= 16'hf037;
    clk = 1'b1;
    #1;
    if (v !== 8'h79) $fatal(1, "s6 v: got %b expected %b", v, 8'h79);
    if (rc_0 !== 8'h79) $fatal(1, "s6 rc_0: got %b expected %b", rc_0, 8'h79);
    if (rb_0 !== 8'h79) $fatal(1, "s6 rb_0: got %b expected %b", rb_0, 8'h79);
    if (lw_0 !== 8'h79) $fatal(1, "s6 lw_0: got %b expected %b", lw_0, 8'h79);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s6 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 7 (model candidate 1, tags -)
    sn_0 = wn_0;
    b1 = 16'h2d1b;
    clk = 1'b0;
    #1;
    if (v !== 8'hc1) $fatal(1, "s7 v: got %b expected %b", v, 8'hc1);
    if (rc_0 !== 8'hc1) $fatal(1, "s7 rc_0: got %b expected %b", rc_0, 8'hc1);
    if (rb_0 !== 8'hc1) $fatal(1, "s7 rb_0: got %b expected %b", rb_0, 8'hc1);
    if (lw_0 !== 8'hc1) $fatal(1, "s7 lw_0: got %b expected %b", lw_0, 8'hc1);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s7 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 8 (model candidate 1, tags -)
    sn_0 = wn_0;
    b0 = 16'hd2d;
    b1 <= 16'hcb27;
    b1 = 16'hde21;
    clk = 1'b1;
    #1;
    if (v !== 8'h33) $fatal(1, "s8 v: got %b expected %b", v, 8'h33);
    if (rc_0 !== 8'h33) $fatal(1, "s8 rc_0: got %b expected %b", rc_0, 8'h33);
    if (rb_0 !== 8'h33) $fatal(1, "s8 rb_0: got %b expected %b", rb_0, 8'h33);
    if (lw_0 !== 8'h33) $fatal(1, "s8 lw_0: got %b expected %b", lw_0, 8'h33);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s8 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 9 (model candidate 0, tags -)
    sn_0 = wn_0;
    b1 = 16'h94e1;
    b1 <= 16'he1c;
    b0 = 16'h8759;
    clk = 1'b0;
    #1;
    if (v !== 8'hdf) $fatal(1, "s9 v: got %b expected %b", v, 8'hdf);
    if (rc_0 !== 8'hdf) $fatal(1, "s9 rc_0: got %b expected %b", rc_0, 8'hdf);
    if (rb_0 !== 8'hdf) $fatal(1, "s9 rb_0: got %b expected %b", rb_0, 8'hdf);
    if (lw_0 !== 8'hdf) $fatal(1, "s9 lw_0: got %b expected %b", lw_0, 8'hdf);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s9 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 10 (model candidate 1, tags -)
    sn_0 = wn_0;
    b1 = 16'h3f0b;
    #0;
    b0 = 16'h6942;
    clk = 1'b1;
    #1;
    if (v !== 8'hac) $fatal(1, "s10 v: got %b expected %b", v, 8'hac);
    if (rc_0 !== 8'hac) $fatal(1, "s10 rc_0: got %b expected %b", rc_0, 8'hac);
    if (rb_0 !== 8'hac) $fatal(1, "s10 rb_0: got %b expected %b", rb_0, 8'hac);
    if (lw_0 !== 8'hac) $fatal(1, "s10 lw_0: got %b expected %b", lw_0, 8'hac);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s10 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 11 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 = 16'hf5a9;
    #1;
    if (v !== 8'h3) $fatal(1, "s11 v: got %b expected %b", v, 8'h3);
    if (rc_0 !== 8'h3) $fatal(1, "s11 rc_0: got %b expected %b", rc_0, 8'h3);
    if (rb_0 !== 8'h3) $fatal(1, "s11 rb_0: got %b expected %b", rb_0, 8'h3);
    if (lw_0 !== 8'h3) $fatal(1, "s11 lw_0: got %b expected %b", lw_0, 8'h3);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s11 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    $finish;
  end
endmodule
