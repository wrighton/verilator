// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Generated: blocking writers of 'v' in procedures calling tasks and functions, one an
// 'always @*' (which may re-run when a variable only its callee reads changes), and nonblocking
// writes overlapping some of them: reported as before, as BLKANDNBLK (the values each checks are
// those IEEE 1800-2023 gives, in every order it allows)
module t;
  call_star u_star ();
  call_hidden u_hidden ();
endmodule

module call_star;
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

module call_hidden;
  logic [7:0] v = 8'h3a;
  logic [7:0] h = 8'he6;
  logic [0:0] clk = 1'h0;
  logic [15:0] b0 = 16'h6a56;
  logic [15:0] b1 = 16'h3c05;
  logic [15:0] p2 = 16'hf3ec;
  logic [15:0] q10 = 16'h8c10;
  logic [0:0] en10 = 1'h1;
  function void bf0(input logic [0:0] x);
    v[6] = x ^ 1'h0 ^ h[0:0];
  endfunction
  task automatic bt1(input logic [1:0] x);
    v[3:2] = x ^ 2'h3;
  endtask
  task automatic bt2(input logic [2:0] x);
    v[7:5] = x ^ 3'h4;
  endtask
  task automatic nt10(input logic [0:0] x);
    v[7] <= x ^ 1'h0;
  endtask
  function automatic void nf50(input logic [0:0] x);
    v[0] <= x ^ 1'h0;
  endfunction
  function void nf51(input logic [0:0] x);
    v[3] <= x ^ 1'h0;
  endfunction
  always @* bf0(b0[0]);
  always @(b1) bt1(b1[1:0]);
  always @(posedge clk) bt2(p2[2:0]);
  always @(posedge clk) if (en10) nt10(q10[0]);
  logic [7:0] rc_0;
  assign rc_0 = v;
  logic [7:0] rb_0;
  always_comb rb_0 = v;
  logic [7:0] lw_0 = 8'h3a;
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
    if (v !== 8'h3a) $fatal(1, "init v: got %b expected %b", v, 8'h3a);
    if (rc_0 !== 8'h3a) $fatal(1, "init rc_0: got %b expected %b", rc_0, 8'h3a);
    if (rb_0 !== 8'h3a) $fatal(1, "init rb_0: got %b expected %b", rb_0, 8'h3a);
    if (lw_0 !== 8'h3a) $fatal(1, "init lw_0: got %b expected %b", lw_0, 8'h3a);
    // step 1 (model candidate 2, tags -)
    sn_0 = wn_0;
    h = 8'he;
    q10 = 16'h84ce;
    clk = 1'b1;
    #1;
    if (v !== 8'h1a) $fatal(1, "s1 v: got %b expected %b", v, 8'h1a);
    if (rc_0 !== 8'h1a) $fatal(1, "s1 rc_0: got %b expected %b", rc_0, 8'h1a);
    if (rb_0 !== 8'h1a) $fatal(1, "s1 rb_0: got %b expected %b", rb_0, 8'h1a);
    if (lw_0 !== 8'h1a) $fatal(1, "s1 lw_0: got %b expected %b", lw_0, 8'h1a);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s1 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 2 (model candidate 0, tags -)
    sn_0 = wn_0;
    en10 = 1'h1;
    q10 = 16'hfa4d;
    #1;
    if (v !== 8'h1a) $fatal(1, "s2 v: got %b expected %b", v, 8'h1a);
    if (rc_0 !== 8'h1a) $fatal(1, "s2 rc_0: got %b expected %b", rc_0, 8'h1a);
    if (rb_0 !== 8'h1a) $fatal(1, "s2 rb_0: got %b expected %b", rb_0, 8'h1a);
    if (lw_0 !== 8'h1a) $fatal(1, "s2 lw_0: got %b expected %b", lw_0, 8'h1a);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s2 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    // step 3 (model candidate 0, tags -)
    sn_0 = wn_0;
    p2 = 16'hc91a;
    h = 8'h19;
    b1 = 16'hb278;
    clk = 1'b0;
    #0;
    #1;
    if (v !== 8'h1e) $fatal(1, "s3 v: got %b expected %b", v, 8'h1e);
    if (rc_0 !== 8'h1e) $fatal(1, "s3 rc_0: got %b expected %b", rc_0, 8'h1e);
    if (rb_0 !== 8'h1e) $fatal(1, "s3 rb_0: got %b expected %b", rb_0, 8'h1e);
    if (lw_0 !== 8'h1e) $fatal(1, "s3 lw_0: got %b expected %b", lw_0, 8'h1e);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s3 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 4 (model candidate 0, tags -)
    sn_0 = wn_0;
    h = 8'h67;
    p2 = 16'h5fd5;
    clk <= 1'b1;
    #1;
    if (v !== 8'hbe) $fatal(1, "s4 v: got %b expected %b", v, 8'hbe);
    if (rc_0 !== 8'hbe) $fatal(1, "s4 rc_0: got %b expected %b", rc_0, 8'hbe);
    if (rb_0 !== 8'hbe) $fatal(1, "s4 rb_0: got %b expected %b", rb_0, 8'hbe);
    if (lw_0 !== 8'hbe) $fatal(1, "s4 lw_0: got %b expected %b", lw_0, 8'hbe);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s4 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 5 (model candidate 0, tags -)
    sn_0 = wn_0;
    b1 = 16'h9125;
    clk = 1'b0;
    p2 = 16'h2737;
    #1;
    if (v !== 8'hba) $fatal(1, "s5 v: got %b expected %b", v, 8'hba);
    if (rc_0 !== 8'hba) $fatal(1, "s5 rc_0: got %b expected %b", rc_0, 8'hba);
    if (rb_0 !== 8'hba) $fatal(1, "s5 rb_0: got %b expected %b", rb_0, 8'hba);
    if (lw_0 !== 8'hba) $fatal(1, "s5 lw_0: got %b expected %b", lw_0, 8'hba);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s5 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 6 (model candidate 0, tags -)
    sn_0 = wn_0;
    nf51(1'h0);
    #1;
    if (v !== 8'hb2) $fatal(1, "s6 v: got %b expected %b", v, 8'hb2);
    if (rc_0 !== 8'hb2) $fatal(1, "s6 rc_0: got %b expected %b", rc_0, 8'hb2);
    if (rb_0 !== 8'hb2) $fatal(1, "s6 rb_0: got %b expected %b", rb_0, 8'hb2);
    if (lw_0 !== 8'hb2) $fatal(1, "s6 lw_0: got %b expected %b", lw_0, 8'hb2);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s6 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 7 (model candidate 1, tags -)
    sn_0 = wn_0;
    h = 8'h13;
    nf50(1'h0);
    b0 = 16'hdc25;
    en10 = 1'h0;
    p2 = 16'h6954;
    #1;
    if (v !== 8'hb2) $fatal(1, "s7 v: got %b expected %b", v, 8'hb2);
    if (rc_0 !== 8'hb2) $fatal(1, "s7 rc_0: got %b expected %b", rc_0, 8'hb2);
    if (rb_0 !== 8'hb2) $fatal(1, "s7 rb_0: got %b expected %b", rb_0, 8'hb2);
    if (lw_0 !== 8'hb2) $fatal(1, "s7 lw_0: got %b expected %b", lw_0, 8'hb2);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s7 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    // step 8 (model candidate 0, tags -)
    sn_0 = wn_0;
    b0 = 16'he798;
    q10 = 16'hd57b;
    nf51(1'h1);
    h = 8'h19;
    #0;
    clk = 1'b1;
    #1;
    if (v !== 8'h1a) $fatal(1, "s8 v: got %b expected %b", v, 8'h1a);
    if (rc_0 !== 8'h1a) $fatal(1, "s8 rc_0: got %b expected %b", rc_0, 8'h1a);
    if (rb_0 !== 8'h1a) $fatal(1, "s8 rb_0: got %b expected %b", rb_0, 8'h1a);
    if (lw_0 !== 8'h1a) $fatal(1, "s8 lw_0: got %b expected %b", lw_0, 8'h1a);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s8 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 9 (model candidate 1, tags -)
    sn_0 = wn_0;
    h = 8'he6;
    q10 = 16'habc1;
    clk = 1'b0;
    #1;
    if (v !== 8'h1a) $fatal(1, "s9 v: got %b expected %b", v, 8'h1a);
    if (rc_0 !== 8'h1a) $fatal(1, "s9 rc_0: got %b expected %b", rc_0, 8'h1a);
    if (rb_0 !== 8'h1a) $fatal(1, "s9 rb_0: got %b expected %b", rb_0, 8'h1a);
    if (lw_0 !== 8'h1a) $fatal(1, "s9 lw_0: got %b expected %b", lw_0, 8'h1a);
    if ((wn_0 != sn_0) !== 1'b0) $fatal(1, "s9 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b0);
    // step 10 (model candidate 0, tags -)
    sn_0 = wn_0;
    en10 = 1'h0;
    nf50(1'h1);
    p2 = 16'h96fe;
    #1;
    if (v !== 8'h1b) $fatal(1, "s10 v: got %b expected %b", v, 8'h1b);
    if (rc_0 !== 8'h1b) $fatal(1, "s10 rc_0: got %b expected %b", rc_0, 8'h1b);
    if (rb_0 !== 8'h1b) $fatal(1, "s10 rb_0: got %b expected %b", rb_0, 8'h1b);
    if (lw_0 !== 8'h1b) $fatal(1, "s10 lw_0: got %b expected %b", lw_0, 8'h1b);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s10 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    // step 11 (model candidate 0, tags -)
    sn_0 = wn_0;
    p2 = 16'h5254;
    nf51(1'h0);
    h = 8'he4;
    nf50(1'h1);
    en10 = 1'h0;
    #1;
    if (v !== 8'h13) $fatal(1, "s11 v: got %b expected %b", v, 8'h13);
    if (rc_0 !== 8'h13) $fatal(1, "s11 rc_0: got %b expected %b", rc_0, 8'h13);
    if (rb_0 !== 8'h13) $fatal(1, "s11 rb_0: got %b expected %b", rb_0, 8'h13);
    if (lw_0 !== 8'h13) $fatal(1, "s11 lw_0: got %b expected %b", lw_0, 8'h13);
    if ((wn_0 != sn_0) !== 1'b1) $fatal(1, "s11 woke_0: got %b expected %b", (wn_0 != sn_0), 1'b1);
    $finish;
  end
endmodule
