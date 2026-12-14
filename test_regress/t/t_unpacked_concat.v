// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Yutetsu TAKATSUKASA
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  typedef int ai3_t[1:3];
  typedef enum logic [1:0] {
    E0,
    E1,
    E2
  } enum_t;
  ai3_t a3;
  int a9[1:9];

  logic [2:0] s0;
  logic [2:0] s1[1:3];
  logic [2:0] s1b[3:1];
  logic [2:0] s3[2:8];
  logic [2:0] s3b[8:2];

  // Arrays spliced into concatenations evaluated as constants
  function automatic int f_spliced(int k);
    int a[2];
    int b[4];
    a = '{1, 2};
    b = {a, 5, 6};
    return b[k];
  endfunction
  typedef int a2_t[2];
  function automatic a2_t f_pair();
    return '{1, 2};
  endfunction

  initial begin
    begin
      localparam int L0 = f_spliced(0);
      localparam int L1 = f_spliced(1);
      localparam int L2 = f_spliced(2);
      localparam int L3 = f_spliced(3);
      localparam int P[4] = {f_pair(), 7, 8};
      `checkd(L0, 1);
      `checkd(L1, 2);
      `checkd(L2, 5);
      `checkd(L3, 6);
      `checkd(P[0], 1);
      `checkd(P[1], 2);
      `checkd(P[2], 7);
      `checkd(P[3], 8);
    end
    begin  // A constant array value spliced in
      int x3[3];
      x3 = {a2_t'{1, 2}, 3};
      `checkd(x3[0], 1);
      `checkd(x3[1], 2);
      `checkd(x3[2], 3);
    end
    begin  // Arrays spliced in, of elements that are themselves arrays
      logic [7:0] e[2:0];
      logic [7:0] e3[3:1][2:0];
      logic [7:0] e4[3:0][2:0];
      logic [7:0] e5[4:0][2:0];
      foreach (e[j]) e[j] = 8'(100 + j);
      foreach (e4[i, j]) e4[i][j] = 8'(i * 3 + j);
      e3[3:1] = {e4[1:0], e};
      foreach (e[j]) begin
        `checkd(e3[3][j], e4[1][j]);
        `checkd(e3[2][j], e4[0][j]);
        `checkd(e3[1][j], e[j]);
      end
      e5 = {e, e4};
      foreach (e[j]) begin
        `checkd(e5[4][j], e[j]);
        `checkd(e5[3][j], e4[3][j]);
        `checkd(e5[2][j], e4[2][j]);
        `checkd(e5[1][j], e4[1][j]);
        `checkd(e5[0][j], e4[0][j]);
      end
    end
    begin  // An array of enums spliced in
      enum_t en2[2];
      enum_t en3[3];
      en2 = '{E1, E2};
      en3 = {en2, E0};
      `checkd(en3[0], E1);
      `checkd(en3[1], E2);
      `checkd(en3[2], E0);
    end
    begin  // Queues and dynamic arrays spliced in, of a size known at run time
      typedef int int_q_t[$];
      int q[$];
      int d[];
      int_q_t tq;
      string sq[$];
      int_q_t qq[$];
      int i2[2];
      int i3[3];
      int i4d[4:1];
      string str3[3];
      int_q_t qa[2];
      int_q_t qe[1];
      int_q_t qe2[2];
      int i3d[3:1];
      int s2d[2:1];
      int i4[4];
      q = {1, 2};
      d = new[2];
      d[0] = 5;
      d[1] = 6;
      tq = q;
      sq = {"a", "b"};
      qq = {q, q};
      i2 = {q};
      `checkd(i2[0], 1);
      `checkd(i2[1], 2);
      i3 = {3, q};
      `checkd(i3[0], 3);
      `checkd(i3[2], 2);
      i2 = {d};
      `checkd(i2[1], 6);
      i2 = {tq};
      `checkd(i2[0], 1);
      i4d = {i2, d};
      `checkd(i4d[4], 1);
      `checkd(i4d[3], 2);
      `checkd(i4d[2], 5);
      `checkd(i4d[1], 6);
      str3 = {sq, "x"};
      `checks(str3[0], "a");
      `checks(str3[1], "b");
      `checks(str3[2], "x");
      qa = {qq};
      `checkd(qa[1][1], 2);
      qa = {q, q};  // Elements
      `checkd(qa[1][0], 1);
      // A dynamic array assignable to a queue element is that element
      qe = {d};
      `checkd(qe[0].size(), 2);
      `checkd(qe[0][0], 5);
      `checkd(qe[0][1], 6);
      qe2 = {d, q};
      `checkd(qe2[0].size(), 2);
      `checkd(qe2[0][1], 6);
      `checkd(qe2[1].size(), 2);
      `checkd(qe2[1][0], 1);
      // Also a queue for an element that is a dynamic array, and of an equivalent element type
      begin
        typedef int da_t[];
        typedef int unsigned uq_t[$];
        da_t de[2];
        uq_t ue[1];
        bit [31:0] bd[];
        de = {q, q};
        `checkd(de[1].size(), 2);
        `checkd(de[1][1], 2);
        bd = new[1];
        bd[0] = 32'd9;
        ue = {bd};
        `checkd(ue[0].size(), 1);
        `checkd(ue[0][0], 9);
      end
      // Also of the same enum
      begin
        typedef enum bit [6:0] {EA = 7'd13, EB = 7'd42} e_t;
        typedef e_t eq_t[$];
        eq_t ee[1];
        e_t ed[];
        ed = new[2];
        ed[0] = EB;
        ed[1] = EA;
        ee = {ed};
        `checkd(ee[0].size(), 2);
        `checkd(ee[0][0], EB);
        `checkd(ee[0][1], EA);
      end
      // Descending fixed-size target and item, in left-to-right order
      i3d = {q, 9};
      `checkd(i3d[3], 1);
      `checkd(i3d[2], 2);
      `checkd(i3d[1], 9);
      s2d[2] = 7;
      s2d[1] = 8;
      i4 = {s2d, q};
      `checkd(i4[0], 7);
      `checkd(i4[1], 8);
      `checkd(i4[2], 1);
      `checkd(i4[3], 2);
    end

    s0 = 3'd1;
    s1[1] = 3'd2;
    s1[2] = 3'd3;
    s1[3] = 3'd4;
    s1b[1] = 3'd5;
    s1b[2] = 3'd6;
    s1b[3] = 3'd7;

    a3 = '{1, 2, 3};
    a9 = {a3, 4, 5, a3, 6};
    if (a9[1] != 1) $stop;
    if (a9[2] != 2) $stop;
    if (a9[3] != 3) $stop;
    if (a9[4] != 4) $stop;
    if (a9[5] != 5) $stop;
    if (a9[6] != 1) $stop;
    if (a9[7] != 2) $stop;
    if (a9[8] != 3) $stop;
    if (a9[9] != 6) $stop;

    s3 = {s0, s1, s1b};
    if (s3[2] != s0) $stop;
    if (s3[3] != s1[1]) $stop;
    if (s3[4] != s1[2]) $stop;
    if (s3[5] != s1[3]) $stop;
    if (s3[6] != s1b[3]) $stop;
    if (s3[7] != s1b[2]) $stop;
    if (s3[8] != s1b[1]) $stop;

    s3[2:8] = {s0, s1[1:2], s1[3], s1b[3], s1b[2:1]};
    if (s3[2] != s0) $stop;
    if (s3[3] != s1[1]) $stop;
    if (s3[4] != s1[2]) $stop;
    if (s3[5] != s1[3]) $stop;
    if (s3[6] != s1b[3]) $stop;
    if (s3[7] != s1b[2]) $stop;
    if (s3[8] != s1b[1]) $stop;

    s3 = {s0, s1[1], s1[2:3], s1b[3:2], s1b[1]};
    if (s3[2] != s0) $stop;
    if (s3[3] != s1[1]) $stop;
    if (s3[4] != s1[2]) $stop;
    if (s3[5] != s1[3]) $stop;
    if (s3[6] != s1b[3]) $stop;
    if (s3[7] != s1b[2]) $stop;
    if (s3[8] != s1b[1]) $stop;

    s3b = {s0, s1, s1b};
    if (s3b[8] != s0) $stop;
    if (s3b[7] != s1[1]) $stop;
    if (s3b[6] != s1[2]) $stop;
    if (s3b[5] != s1[3]) $stop;
    if (s3b[4] != s1b[3]) $stop;
    if (s3b[3] != s1b[2]) $stop;
    if (s3b[2] != s1b[1]) $stop;

    s3b[8:2] = {s0, s1[1:2], s1[3], s1b[3], s1b[2:1]};
    if (s3b[8] != s0) $stop;
    if (s3b[7] != s1[1]) $stop;
    if (s3b[6] != s1[2]) $stop;
    if (s3b[5] != s1[3]) $stop;
    if (s3b[4] != s1b[3]) $stop;
    if (s3b[3] != s1b[2]) $stop;
    if (s3b[2] != s1b[1]) $stop;

    s3b = {s0, s1[1], s1[2:3], s1b[3:2], s1b[1]};
    if (s3b[8] != s0) $stop;
    if (s3b[7] != s1[1]) $stop;
    if (s3b[6] != s1[2]) $stop;
    if (s3b[5] != s1[3]) $stop;
    if (s3b[4] != s1b[3]) $stop;
    if (s3b[3] != s1b[2]) $stop;
    if (s3b[2] != s1b[1]) $stop;

    // An array of elements of another type, or of rows of other bounds, whose range descends,
    // spliced into a queue in its left-to-right order (IEEE 1800-2023 10.10)
    begin
      typedef int irow_t[9:8];
      typedef int isrc_t[3:2];
      bit [31:0] ab[3:2];
      int unsigned uq[$];
      isrc_t mi[3:2];
      irow_t qi[$];
      irow_t itail;
      ab[3] = 3;
      ab[2] = 2;
      uq = {ab, 9};
      `checkd(uq.size(), 3);
      `checkd(uq[0], 3);
      `checkd(uq[1], 2);
      `checkd(uq[2], 9);
      mi[3] = '{1, 2};
      mi[2] = '{3, 4};
      itail = '{5, 6};
      qi = {mi, itail};
      `checkd(qi.size(), 3);
      `checkd(qi[0][9], 1);
      `checkd(qi[0][8], 2);
      `checkd(qi[1][9], 3);
      `checkd(qi[1][8], 4);
      `checkd(qi[2][9], 5);
    end
    // Single-element arrays of another element type
    begin
      bit [31:0] e0[0:0];
      bit [31:0] e3[3:3];
      int unsigned uq2[$];
      e0[0] = 4;
      e3[3] = 5;
      uq2 = {e0, 6, e3};
      `checkd(uq2.size(), 3);
      `checkd(uq2[0], 4);
      `checkd(uq2[1], 6);
      `checkd(uq2[2], 5);
    end
    // The same into a dynamic array
    begin
      bit [31:0] ab[3:2];
      bit [31:0] e0[0:0];
      bit [31:0] e3[3:3];
      int unsigned ud[];
      ab[3] = 3;
      ab[2] = 2;
      e0[0] = 4;
      e3[3] = 5;
      ud = {ab, 9};
      `checkd(ud.size(), 3);
      `checkd(ud[0], 3);
      `checkd(ud[1], 2);
      `checkd(ud[2], 9);
      ud = {e0, 6, e3};
      `checkd(ud.size(), 3);
      `checkd(ud[0], 4);
      `checkd(ud[1], 6);
      `checkd(ud[2], 5);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
