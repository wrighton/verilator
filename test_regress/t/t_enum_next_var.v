// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 15) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Test: sparse non-monotonic 4-bit enum
  typedef enum logic [3:0] {
    E4A = 4'd9,
    E4B = 4'd2,
    E4C = 4'd14,
    E4D = 4'd5
  } e4_t;
  e4_t e4_seq[4] = '{E4A, E4B, E4C, E4D};
  always @(posedge clk) begin
    e4_t e;
    int unsigned n;
    e = e4_seq[cyc % 4];
    n = cyc;
    `checkh(e.next(n), e4_seq[(cyc + n) % 4]);
    `checkh(e.prev(n), e4_seq[(cyc + 4 * n - n) % 4]);
    n = 0;
    `checkh(e.next(n), e);
    `checkh(e.prev(n), e);
    n = 4 * cyc + 1;
    `checkh(e.next(n), e.next(1));
    `checkh(e.prev(n), e.prev(1));
    n = 32'hffff_ffff;
    `checkh(e.next(n), e.next(32'hffff_ffff));
    `checkh(e.prev(n), e.prev(32'hffff_ffff));
    n = cyc + 1;
    `checkh(e4_t'(4'd0 + cyc[1:0] * 4'd4).next(n), 4'd0);
    `checkh(e4_t'(4'd3 + cyc[1:0] * 4'd4).prev(n), 4'd0);
  end

  // Test: a step narrower than 32 bits is converted to the int unsigned argument, constant or
  // not (IEEE 1800-2023 6.19.5.3, 10.8)
  typedef enum logic [2:0] {
    E5A = 3'd1,
    E5B = 3'd2,
    E5C = 3'd3,
    E5D = 3'd4,
    E5E = 3'd5
  } e5_t;
  localparam bit [2:0] K3 = 0;
  localparam byte unsigned KU = 200;
  localparam byte unsigned KV = 100;
  // verilator lint_off WIDTHEXPAND
  always @(posedge clk) begin
    e5_t e;
    bit [2:0] k3;
    byte unsigned u;
    byte unsigned v;
    e = E5B;
    k3 = 0;
    u = 200;
    v = 100;
    `checkh(e.next(K3 - 3'd1), E5B);
    `checkh(e.next(k3 - 3'd1), E5B);
    `checkh(e.next(3'd0 - 3'd1), E5B);
    `checkh(e.prev(K3 - 3'd1), e.prev(k3 - 3'd1));
    `checkh(e.next(KU + KV), E5B);
    `checkh(e.next(u + v), E5B);
  end
  // verilator lint_on WIDTHEXPAND

  // Test: signed enum with large and negative values
  typedef enum int {
    SA = -100000,
    SB = 7,
    SC = 'h7fff_fff0,
    SD = -1,
    SE = 0
  } s_t;
  s_t s_seq[5] = '{SA, SB, SC, SD, SE};
  always @(posedge clk) begin
    s_t s;
    int k;
    byte b;
    s = s_seq[(cyc * 3) % 5];
    k = cyc;
    `checkh(s.next(k), s_seq[(cyc * 3 + k) % 5]);
    `checkh(s.prev(k + 5), s_seq[(cyc * 3 + 5 * k - k) % 5]);
    k = -1;
    `checkh(s.next(k), s.next(32'hffff_ffff));
    b = -2;
    `checkh(s.prev(b), s.prev(-2));
    `checkh(s_t'(cyc + 8).next(k), 0);
    `checkh(s_t'(cyc + 8).prev(0), 0);
  end

  // Test: a value above every member is not a member, so gives the default value
  typedef enum {
    VA,
    VB,
    VC,
    VD
  } v_t;
  typedef enum bit [6:0] {
    WA = 7'd1,
    WB = 7'd2,
    WC = 7'd4
  } w_t;
  always @(posedge clk) begin
    int unsigned n;
    n = cyc;
    `checkh(v_t'(cyc + 4).next(n), VA);
    `checkh(v_t'(cyc + 4).prev(n), VA);
    `checkh(v_t'(9).next(n + 2), VA);
    `checkh(v_t'(9).prev(n + 1), VA);
    `checkh(w_t'(7'd5 + 7'(cyc)).next(n), 7'd0);
    `checkh(w_t'(7'd127 - 7'(cyc)).prev(n), 7'd0);
  end

  // Test: narrow steps are extended to 32 bits as arguments
  typedef enum logic [3:0] {
    X0 = 4'hf, X1 = 4'h7, X2 = 4'hb, X3 = 4'hd, X4 = 4'ha, X5 = 4'h4,
    X6 = 4'h1, X7 = 4'hc, X8 = 4'h9, X9 = 4'h2, X10 = 4'h5
  } x_t;
  x_t x_seq[11] = '{X0, X1, X2, X3, X4, X5, X6, X7, X8, X9, X10};
  always @(posedge clk) begin
    x_t x;
    byte b;
    shortint h;
    byte unsigned u;
    byte unsigned v;
    byte sb;
    bit [3:0] c;
    int unsigned n;
    x = x_seq[cyc % 11];
    b = -2;
    h = -16'sd5;
    u = 200;
    v = 100;
    sb = -14;
    c = 13;
    n = cyc;
    `checkh(x.next(b), x_seq[(cyc + 2) % 11]);
    `checkh(x.prev(b), x_seq[(cyc + 9) % 11]);
    `checkh(x.next(h), x.next(-5));
    // verilator lint_off WIDTHEXPAND
    `checkh(x.next(u + v), x_seq[(cyc + 3) % 11]);
    `checkh(x.prev(u + v), x_seq[(cyc + 8) % 11]);
    `checkh(x.next(sb >>> 1), x_seq[(cyc + 8) % 11]);
    `checkh(x.next(sb / 8'sd3), x);
    `checkh(x.next(c ** 2), x_seq[(cyc + 4) % 11]);
    `checkh(x.next(c << 4), x_seq[(cyc + 10) % 11]);
    // verilator lint_on WIDTHEXPAND
    `checkh(x.next(n).next(n).prev(n).next(n).prev(n).next(n).prev(n).next(n).prev(n).next(n),
            x.next(2 * n));
  end

  // Test: 64-bit enum
  typedef enum bit [63:0] {
    QA = 64'hffff_0000_0000_0001,
    QB = 64'h3,
    QC = 64'h8000_0000_0000_0000
  } q_t;
  q_t q_seq[3] = '{QA, QB, QC};
  always @(posedge clk) begin
    q_t q;
    q = q_seq[cyc % 3];
    `checkh(q.next(cyc), q_seq[(2 * cyc) % 3]);
    `checkh(q.prev(cyc * 7), q_seq[(cyc + 2 * 7 * cyc) % 3]);
  end

  // Test: side effects evaluated once
  int step_calls = 0;
  int value_calls = 0;
  function automatic int unsigned step_of(int i);
    ++step_calls;
    return i;
  endfunction
  function automatic e4_t value_of(int i);
    ++value_calls;
    return e4_seq[i % 4];
  endfunction
  always @(posedge clk) begin
    e4_t got;
    got = value_of(cyc).next(step_of(cyc + 2));
    `checkh(got, e4_seq[(2 * cyc + 2) % 4]);
    got = value_of(cyc + 1).prev(step_of(1));
    `checkh(got, e4_seq[cyc % 4]);
    `checkd(step_calls, 2 * cyc + 2);
    `checkd(value_calls, 2 * cyc + 2);
  end

endmodule
