// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Items of an unpacked array concatenation assigned to a fixed-size array keep their
// self-determined type and width, and are extended by their own signedness
// (IEEE 1800-2023 10.7, 10.10)

class ClsB;
  int x;
endclass

class ClsD extends ClsB;
endclass

module t;
  typedef struct {
    int a;
    int b;
  } s_t;
  s_t sf[2];
  logic [7:0] c;
  logic [7:0] a8;
  logic [15:0] n;
  logic [15:0] dst[3];
  logic [15:0] dsd[2:0];
  logic [15:0] lq[$];
  byte b;
  int unsigned u2[2];
  int unsigned u3[3];
  int unsigned uq[$];
  bit sel;

  initial begin
    c = 8'h01;
    a8 = 8'hff;
    n = 16'h0002;
    b = -1;
    sel = 1'b0;
    // Self-determined operators
    // verilator lint_off WIDTHEXPAND
    dst = {~c, 16'h1, n};
    // verilator lint_on WIDTHEXPAND
    `checkh(dst[0], 16'h00fe);
    // Also in a conditional item, typed by its operands
    sel = 1'b1;
    // verilator lint_off WIDTHEXPAND
    dst = {sel ? ~c : 8'h0, 16'h1, n};
    // verilator lint_on WIDTHEXPAND
    `checkh(dst[0], 16'h00fe);
    sel = 1'b0;
    `checkh(dst[1], 16'h0001);
    `checkh(dst[2], 16'h0002);
    // verilator lint_off WIDTHEXPAND
    dst = {a8 + c, -c, n};
    // verilator lint_on WIDTHEXPAND
    `checkh(dst[0], 16'h0000);
    `checkh(dst[1], 16'h00ff);
    `checkh(dst[2], 16'h0002);
    // verilator lint_off WIDTHEXPAND
    dsd = {~c, 16'h1, n};
    // verilator lint_on WIDTHEXPAND
    `checkh(dsd[2], 16'h00fe);
    `checkh(dsd[1], 16'h0001);
    `checkh(dsd[0], 16'h0002);
    // Signed values into wider unsigned elements
    // verilator lint_off WIDTHEXPAND
    u2 = {b, b};
    // verilator lint_on WIDTHEXPAND
    `checkh(u2[0], 32'hffffffff);
    `checkh(u2[1], 32'hffffffff);
    // verilator lint_off WIDTHEXPAND
    u2 = {8'shff, 8'sh01};
    // verilator lint_on WIDTHEXPAND
    `checkh(u2[0], 32'hffffffff);
    `checkh(u2[1], 32'h00000001);
    // A conditional item, typed by its operands
    // verilator lint_off WIDTHEXPAND
    u2 = {sel ? b : 8'sh02, 32'h5};
    // verilator lint_on WIDTHEXPAND
    `checkh(u2[0], 32'h00000002);
    sel = 1'b1;
    // verilator lint_off WIDTHEXPAND
    u2 = {sel ? b : 8'sh02, 32'h5};
    // verilator lint_on WIDTHEXPAND
    `checkh(u2[0], 32'hffffffff);
    sel = 1'b0;
    `checkh(u2[1], 32'h00000005);
    // Beside a queue, the number of elements known at run time
    lq = '{16'h0005};
    // verilator lint_off WIDTHEXPAND
    dst = {~c, lq, n};
    // verilator lint_on WIDTHEXPAND
    `checkh(dst[0], 16'h00fe);
    `checkh(dst[1], 16'h0005);
    `checkh(dst[2], 16'h0002);
    uq = '{32'h7};
    // verilator lint_off WIDTHEXPAND
    u3 = {b, uq, 8'sh80};
    // verilator lint_on WIDTHEXPAND
    `checkh(u3[0], 32'hffffffff);
    `checkh(u3[1], 32'h00000007);
    `checkh(u3[2], 32'hffffff80);
    // Assignment patterns of the element type as items
    sf = {s_t'{1, 2}, s_t'{3, 4}};
    `checkh(sf[0].a, 1);
    `checkh(sf[0].b, 2);
    `checkh(sf[1].a, 3);
    `checkh(sf[1].b, 4);
    // Braces of scalars are a concatenation, an element
    dst = {{a8, c}, 16'h1, n};
    `checkh(dst[0], 16'hff01);
    `checkh(dst[1], 16'h0001);
    // Arrays of elements of an equivalent type, or of a derived class, are spliced, each element
    // assigned by position (IEEE 1800-2023 7.6, 10.10)
    begin
      typedef int p2[1:0];
      int m01[2][0:1];
      int mq[$][0:1];
      p2 f[3];
      m01[0] = '{1, 2};
      m01[1] = '{3, 4};
      f = {m01, p2'{5, 6}};
      `checkh(f[0][1], 1);
      `checkh(f[0][0], 2);
      `checkh(f[1][1], 3);
      `checkh(f[1][0], 4);
      `checkh(f[2][1], 5);
      `checkh(f[2][0], 6);
      mq.push_back(m01[1]);
      f = {p2'{7, 8}, mq, m01[0]};
      `checkh(f[1][1], 3);
      `checkh(f[1][0], 4);
      `checkh(f[2][1], 1);
    end
    begin
      bit [31:0] bq[2];
      int unsigned a[3];
      bq = '{32'd1, 32'd2};
      a = {bq, 7};
      `checkh(a[0], 1);
      `checkh(a[1], 2);
      `checkh(a[2], 7);
    end
    begin
      ClsB bh[4];
      ClsD dh[2];
      dh[0] = new;
      dh[1] = new;
      dh[0].x = 1;
      dh[1].x = 2;
      bh = {dh, dh};
      `checkh(bh[0].x, 1);
      `checkh(bh[3].x, 2);
      if (bh[2] != dh[0]) `stop;
    end
    // Elements of an equivalent type in arrays of other bounds, a descending outer range, and
    // derived class handles, each assigned by position (IEEE 1800-2023 7.6, 10.10)
    begin
      typedef int l_t[0:1];
      typedef int h_t[8:7];
      h_t ha[2:1];
      l_t lr[3:1];
      ha = '{h_t'{1, 2}, h_t'{3, 4}};
      lr = {ha, l_t'{8, 9}};
      `checkh(lr[3][0], 1);
      `checkh(lr[3][1], 2);
      `checkh(lr[2][0], 3);
      `checkh(lr[2][1], 4);
      `checkh(lr[1][0], 8);
    end
    begin
      typedef struct packed {
        logic [6:0] a;
        logic [7:0] b;
      } ps_t;
      logic [14:0] pa[2:1];
      ps_t pr[3:1];
      pa = '{15'h2100, 15'h0180};
      pr = {pa, ps_t'{7'h20, 8'h01}};
      `checkh(pr[3], 15'h2100);
      `checkh(pr[2], 15'h0180);
      `checkh(pr[1], 15'h2001);
    end
    begin
      ClsD di[3:2];
      ClsB bb;
      ClsB br[7:5];
      di[3] = new;
      di[3].x = 1;
      di[2] = new;
      di[2].x = 2;
      bb = new;
      bb.x = 3;
      br = {di, bb};
      `checkh(br[7].x, 1);
      `checkh(br[6].x, 2);
      `checkh(br[5].x, 3);
    end
    // An array of elements of another type, whose range descends, beside a queue item, keeps
    // its left-to-right order (IEEE 1800-2023 10.10)
    begin
      bit [31:0] ab[3:2];
      int unsigned uqi[$];
      int unsigned ud[3];
      ClsD dd[3:2];
      ClsB bqi[$];
      ClsB bd[3];
      ab[3] = 3;
      ab[2] = 2;
      uqi = {9};
      ud = {ab, uqi};
      `checkh(ud[0], 3);
      `checkh(ud[1], 2);
      `checkh(ud[2], 9);
      dd[3] = new;
      dd[3].x = 3;
      dd[2] = new;
      dd[2].x = 2;
      bqi.push_back(dd[3]);
      bd = {dd, bqi};
      `checkh(bd[0].x, 3);
      `checkh(bd[1].x, 2);
      if (bd[2] != dd[3]) `stop;
    end
    // Arrays of elements of an equivalent type, or of a derived class, assigned by position
    // (IEEE 1800-2023 7.6)
    begin
      typedef int p2[1:0];
      int m01[2][0:1];
      p2 f[3];
      ClsD dh[1];
      ClsB bh2[2];
      m01[0] = '{1, 2};
      m01[1] = '{3, 4};
      f = {m01, p2'{5, 6}};
      `checkh(f[0][1], 1);
      `checkh(f[0][0], 2);
      `checkh(f[1][1], 3);
      `checkh(f[1][0], 4);
      `checkh(f[2][1], 5);
      `checkh(f[2][0], 6);
      dh[0] = new;
      bh2 = {dh, dh};
      if (bh2[0] != dh[0]) `stop;
      if (bh2[1] != dh[0]) `stop;
    end
    // An array of enums for elements of the enum's base type, to which they are assigned
    begin
      typedef enum bit [2:0] {
        EA = 3'd1,
        EB = 3'd6
      } e_t;
      typedef e_t er_t[2];
      e_t es[1];
      bit [2:0] eb[2];
      e_t erow[2][2];
      er_t edr[3];
      es[0] = EB;
      eb = {es, 3'd2};
      `checkh(eb[0], 3'd6);
      `checkh(eb[1], 3'd2);
      // Rows of the same enum
      erow[0] = '{EA, EB};
      erow[1] = '{EB, EA};
      edr = {erow, er_t'{EA, EA}};
      `checkh(edr[0][1], EB);
      `checkh(edr[1][0], EB);
      `checkh(edr[2][1], EA);
    end
    // Single-element arrays of another element type, beside a queue item
    begin
      bit [31:0] s0[0:0];
      bit [31:0] s3[3:3];
      int unsigned uq1[$];
      int unsigned ud3[3];
      s0[0] = 4;
      s3[3] = 5;
      uq1 = {6};
      ud3 = {s0, uq1, s3};
      `checkh(ud3[0], 4);
      `checkh(ud3[1], 6);
      `checkh(ud3[2], 5);
    end
    // Braces of strings are a string concatenation, also with a replication not constant
    begin
      string sd[2];
      int rn;
      rn = 2;
      sd = {{rn{"a"}}, {0{"b"}}};
      if (sd[0] != "aa") `stop;
      if (sd[1] != "") `stop;
    end
    // Braces in a conditional item of strings are a string concatenation too
    begin
      string sd[2];
      string sq[$];
      string sq2[$];
      string s;
      int rn;
      s = "b";
      rn = 2;
      for (int k = 0; k < 2; ++k) begin
        sel = k[0];
        sd = {sel ? s : {rn{"a"}}, s};
        sq = {sel ? s : {rn{"a"}}, s};
        sq2 = {sel ? {rn{"a"}} : s, s};
        if (sd[0] != (sel ? "b" : "aa")) `stop;
        if (sd[1] != "b") `stop;
        `checkh(sq.size(), 2);
        if (sq[0] != (sel ? "b" : "aa")) `stop;
        if (sq[1] != "b") `stop;
        `checkh(sq2.size(), 2);
        if (sq2[0] != (sel ? "aa" : "b")) `stop;
        if (sq2[1] != "b") `stop;
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
