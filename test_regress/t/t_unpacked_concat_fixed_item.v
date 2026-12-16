// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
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
    // So are the rows of a queue or dynamic array, beside a typed row
    begin
      typedef int r01_t[0:1];
      typedef int r02_t[0:2];
      int d01[][0:1];
      r01_t q01[$];
      int d02[][0:2];
      int f10[0:0][1:0];
      int f20[0:2][2:0];
      r01_t e;
      d01 = new[1];
      d01[0][0] = 1;
      d01[0][1] = 2;
      f10 = {d01};
      `checkh(f10[0][1], 1);
      `checkh(f10[0][0], 2);
      e[0] = 3;
      e[1] = 4;
      q01.push_back(e);
      f10 = {q01};
      `checkh(f10[0][1], 3);
      `checkh(f10[0][0], 4);
      d02 = new[2];
      foreach (d02[i, j]) d02[i][j] = i * 10 + j;
      f20 = {d02, r02_t'{7, 8, 9}};
      `checkh(f20[0][2], 0);
      `checkh(f20[0][0], 2);
      `checkh(f20[1][2], 10);
      `checkh(f20[1][0], 12);
      `checkh(f20[2][2], 7);
    end
    // Also into a queue or dynamic array, beside a fixed-size array, with rows of rows, string
    // elements, rows of non-zero bounds or of typedefs, and from an associative array
    begin
      typedef int up_t[1:2];
      typedef int down_t[2:1];
      int rows[][0:1];
      int fixedRows[0:0][0:1];
      int tq[$][1:0];
      int td[][1:0];
      int f2[0:1][1:0];
      int deep[][0:1][0:2];
      int fBoth[0:0][1:0][2:0];
      int fOuter[0:0][1:0][0:2];
      int fInner[0:0][0:1][2:0];
      string strs[][0:1];
      string fStrs[0:0][1:0];
      int nz[][1:2];
      int tnz[$][2:1];
      up_t qu[$];
      down_t tdown[$];
      int arows[int][0:1];
      int ta[$][1:0];
      rows = new[2];
      foreach (rows[i, j]) rows[i][j] = i * 10 + j;
      tq = {rows};
      `checkh(tq[0][1], 0);
      `checkh(tq[0][0], 1);
      `checkh(tq[1][1], 10);
      td = {rows};
      `checkh(td[1][0], 11);
      fixedRows[0][0] = 5;
      fixedRows[0][1] = 6;
      rows = new[1];
      rows[0][0] = 7;
      rows[0][1] = 8;
      f2 = {fixedRows, rows};
      `checkh(f2[0][1], 5);
      `checkh(f2[1][1], 7);
      `checkh(f2[1][0], 8);
      deep = new[1];
      foreach (deep[i, j, k]) deep[i][j][k] = j * 10 + k + 1;
      fBoth = {deep};
      fOuter = {deep};
      fInner = {deep};
      foreach (deep[i, j, k]) begin
        `checkh(fBoth[i][1-j][2-k], deep[i][j][k]);
        `checkh(fOuter[i][1-j][k], deep[i][j][k]);
        `checkh(fInner[i][j][2-k], deep[i][j][k]);
      end
      strs = new[1];
      strs[0][0] = "a";
      strs[0][1] = "b";
      fStrs = {strs};
      `checks(fStrs[0][1], "a");
      `checks(fStrs[0][0], "b");
      nz = new[1];
      nz[0][1] = 21;
      nz[0][2] = 22;
      tnz = {nz};
      `checkh(tnz[0][2], 21);
      `checkh(tnz[0][1], 22);
      qu.push_back(up_t'{31, 32});
      tdown = {qu};
      `checkh(tdown[0][2], 31);
      `checkh(tdown[0][1], 32);
      arows[9] = '{43, 44};
      arows[5] = '{41, 42};
      ta = {arows};
      `checkh(ta[0][1], 41);
      `checkh(ta[0][0], 42);
      `checkh(ta[1][1], 43);
      `checkh(ta[1][0], 44);
    end
    // Also with rows named by a typedef on either side, into rows of the same direction or of
    // another kind
    begin
      typedef int up_t[1:2];
      typedef int down_t[2:1];
      typedef int vq_t[$];
      up_t qu[$];
      int iu[$][1:2];
      int td[][2:1];
      down_t tdd[$];
      up_t tup[$];
      vq_t tv[$];
      qu.push_back(up_t'{51, 52});
      td = {qu};
      `checkh(td[0][2], 51);
      `checkh(td[0][1], 52);
      iu.push_back(qu[0]);
      tdd = {iu};
      `checkh(tdd[0][2], 51);
      `checkh(tdd[0][1], 52);
      tup = {iu};
      `checkh(tup[0][1], 51);
      `checkh(tup[0][2], 52);
      tv = {qu};
      `checkh(tv[0].size(), 2);
      `checkh(tv[0][0], 51);
      `checkh(tv[0][1], 52);
    end
    // Also rows below another dynamic dimension or a fixed-size one
    begin
      typedef int up_t[0:1];
      typedef int down_t[1:0];
      typedef up_t ups_t[];
      typedef down_t downs_t[];
      int nest[][][0:1];
      int tnest[$][][1:0];
      ups_t cells[][0:1];
      downs_t tcells[$][1:0];
      nest = new[1];
      nest[0] = new[2];
      foreach (nest[0][j]) nest[0][j] = '{j * 10 + 1, j * 10 + 2};
      tnest = {nest};
      `checkh(tnest[0][1][1], 11);
      `checkh(tnest[0][1][0], 12);
      cells = new[1];
      cells[0][0] = new[1];
      cells[0][1] = new[1];
      cells[0][0][0] = '{31, 42};
      cells[0][1][0] = '{55, 76};
      tcells = {cells};
      `checkh(tcells[0][1][0][1], 31);
      `checkh(tcells[0][1][0][0], 42);
      `checkh(tcells[0][0][0][1], 55);
      `checkh(tcells[0][0][0][0], 76);
    end
    // Also those of an element, or of item rows that are fixed-size arrays or queues
    begin
      int nest[][][0:1];
      int e[][0:1];
      int tn[$][][1:0];
      int m[][0:1][][0:2];
      int n2[$][0:1][][2:0];
      int qr[][$][0:1];
      int tqr[$][$][1:0];
      nest = new[2];
      foreach (nest[i]) begin
        nest[i] = new[1];
        nest[i][0] = '{i * 100 + 1, i * 100 + 2};
      end
      e = nest[1];
      tn = {e};
      `checkh(tn[0][0][1], 101);
      tn = {nest[1], nest[0]};
      `checkh(tn[0][0][1], 101);
      `checkh(tn[1][0][0], 2);
      m = new[1];
      foreach (m[0][j]) begin
        m[0][j] = new[1];
        m[0][j][0] = '{j * 10 + 1, j * 10 + 2, j * 10 + 3};
      end
      n2 = {m};
      `checkh(n2[0][1][0][2], 11);
      `checkh(n2[0][1][0][0], 13);
      qr = new[1];
      qr[0].push_back('{21, 22});
      tqr = {qr};
      `checkh(tqr[0][0][1], 21);
    end
    // Not yet rows below a bounded queue that is an element, nor a fixed-size item of such rows
    // into a fixed-size target
    begin
      int ba[][$:2][0:1];
      int bq[$][$:2][1:0];
      int f[0:1][][0:1];
      int ff[0:1][][1:0];
      ba = new[1];
      ba[0] = '{'{11, 12}};
      bq = {ba};
      `checkh(bq[0].size(), 1);
      foreach (f[i]) f[i] = new[1];
      ff = {f};
      `checkh(ff[1].size(), 1);
    end
    // Rows of descending range into rows that are queues
    begin
      typedef int vq_t[$];
      int dq[$][3:1];
      vq_t tv[$];
      dq.push_back('{7, 8, 9});
      tv = {dq};
      `checkh(tv[0].size(), 3);
      `checkh(tv[0][0], 7);
      `checkh(tv[0][1], 8);
      `checkh(tv[0][2], 9);
    end
    // Also into rows of non-zero bounds, beside a fixed-size item of descending range, and from a
    // wildcard-indexed array
    begin
      int e[][2:0];
      int u[$][4:6];
      int fd[1:0][0:1];
      int d1[][0:1];
      int t2[$][1:0];
      int w[*] [0:1];
      int tw[$][1:0];
      e = new[1];
      e[0] = '{61, 62, 63};
      u = {e};
      `checkh(u[0][4], 61);
      `checkh(u[0][5], 62);
      `checkh(u[0][6], 63);
      fd[1] = '{71, 72};
      fd[0] = '{73, 74};
      d1 = new[1];
      d1[0] = '{75, 76};
      t2 = {fd, d1};
      `checkh(t2[0][1], 71);
      `checkh(t2[0][0], 72);
      `checkh(t2[1][1], 73);
      `checkh(t2[2][1], 75);
      `checkh(t2[2][0], 76);
      w["k"] = '{81, 82};
      tw = {w};
      `checkh(tw[0][1], 81);
      `checkh(tw[0][0], 82);
    end
    // A fixed-size item of descending range whose elements are converted gives them left to right
    begin
      ClsD dd[2:0];
      ClsB bq[$];
      foreach (dd[i]) begin
        dd[i] = new;
        dd[i].x = i;
      end
      bq = {dd};
      `checkh(bq[0].x, 2);
      `checkh(bq[1].x, 1);
      `checkh(bq[2].x, 0);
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
