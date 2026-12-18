// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2019 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

module t;
  initial begin
    int q[5];
    int qv[$];  // Value returns
    int qi[$];  // Index returns
    int i;
    string v;

    q = '{1, 2, 2, 4, 3};
    `checkp(q, "'{'h1, 'h2, 'h2, 'h4, 'h3}");

    // NOT tested: with ... selectors

    q.sort;
    `checkp(q, "'{'h1, 'h2, 'h2, 'h3, 'h4}");
    q.sort with (item == 2);
    `checkp(q, "'{'h1, 'h3, 'h4, 'h2, 'h2}");
    q.sort(x) with (x == 3);
    `checkp(q, "'{'h1, 'h4, 'h2, 'h2, 'h3}");

    q.rsort;
    `checkp(q, "'{'h4, 'h3, 'h2, 'h2, 'h1}");
    q.rsort with (item == 2);
    `checkp(q, "'{'h2, 'h2, 'h4, 'h3, 'h1}");

    qv = q.unique;
    `checkp(qv, "'{'h2, 'h4, 'h3, 'h1}");
    qi = q.unique_index;
    qi.sort;
    `checkp(qi, "'{'h0, 'h2, 'h3, 'h4}");
    q.reverse;
    `checkp(q, "'{'h1, 'h3, 'h4, 'h2, 'h2}");
    q.shuffle();
    q.sort;
    `checkp(q, "'{'h1, 'h2, 'h2, 'h3, 'h4}");

    // These require an with clause or are illegal
    // TODO add a lint check that with clause is provided
    qv = q.find with (item == 2);
    `checkp(qv, "'{'h2, 'h2}");
    qv = q.find_first with (item == 2);
    `checkp(qv, "'{'h2}");
    qv = q.find_last with (item == 2);
    `checkp(qv, "'{'h2}");

    qv = q.find with (item == 20);
    `checkp(qv, "'{}");
    qv = q.find_first with (item == 20);
    `checkp(qv, "'{}");
    qv = q.find_last with (item == 20);
    `checkp(qv, "'{}");

    qi = q.find_index with (item == 2);
    qi.sort;
    `checkp(qi, "'{'h1, 'h2}");
    qi = q.find_first_index with (item == 2);
    `checkp(qi, "'{'h1}");
    qi = q.find_last_index with (item == 2);
    `checkp(qi, "'{'h2}");

    qi = q.find_index with (item == 20);
    qi.sort;
    `checkp(qi, "'{}");
    qi = q.find_first_index with (item == 20);
    `checkp(qi, "'{}");
    qi = q.find_last_index with (item == 20);
    `checkp(qi, "'{}");

    // Index results and item.index are int (IEEE 1800-2023 7.12.1, 7.12.4)
    qi = q.find_first_index with (item == 2);
    `checkh(qi[0] - 2 < 0, 1'b1);
    qi = q.unique_index;
    `checkh(qi[0] - 5 < 0, 1'b1);
    qi = q.find_index with (item.index - 2 < 0);
    qi.sort;
    `checkp(qi, "'{'h0, 'h1}");

    qv = q.min;
    `checkp(qv, "'{'h1}");
    qv = q.max;
    `checkp(qv, "'{'h4}");

    // Reduction methods

    i = q.sum;
    `checkh(i, 32'hc);
    i = q.product;
    `checkh(i, 32'h30);

    q = '{32'b1100, 32'b1010, 32'b1100, 32'b1010, 32'b1010};
    i = q.and;
    `checkh(i, 32'b1000);
    i = q.or;
    `checkh(i, 32'b1110);
    i = q.xor;
    `checkh(i, 32'ha);

    q = '{1, 2, 2, 4, 3};
    // `checkp(q, "'{1, 2, 2, 4, 3}");

    i = q.sum with (item + 1);
    `checkh(i, 32'h11);
    i = q.product with (item + 1);
    `checkh(i, 32'h168);

    q = '{32'b1100, 32'b1010, 32'b1100, 32'b1010, 32'b1010};
    i = q.and with (item + 1);
    `checkh(i, 32'b1001);
    i = q.or with (item + 1);
    `checkh(i, 32'b1111);
    i = q.xor with (item + 1);
    `checkh(i, 32'hb);

    // item.index is each element's index (IEEE 1800-2023 7.12.4)
    q = '{5, 4, 3, 2, 1};
    i = q.sum with (item.index);
    `checkh(i, 32'ha);
    i = q.product with (item.index + 1);
    `checkh(i, 32'd120);
    i = q.and with (item.index + 9);
    `checkh(i, 32'h8);
    i = q.or with (item.index);
    `checkh(i, 32'h7);
    i = q.xor with (item.index);
    `checkh(i, 32'h4);
    qv = q.min with (4 - item.index);
    `checkp(qv, "'{'h1}");
    qv = q.max with (item.index);
    `checkp(qv, "'{'h1}");
    qv = q.unique with (item.index / 2);
    `checkp(qv, "'{'h5, 'h3, 'h1}");
    begin
      byte bq[3];
      byte bqv[$];
      bq = '{1, 1, 1};
      bqv = bq.unique with (item.index * 256);
      `checkp(bqv, "'{'h1, 'h1, 'h1}");
      qi = bq.unique_index with (item.index * 256);
      `checkp(qi, "'{'h0, 'h1, 'h2}");
    end
    begin
      longint lq[3];
      longint lqv[$];
      lq = '{64'h1_0000_0000, 5, 2};
      lqv = lq.max with (item);
      `checkp(lqv, "'{'h100000000}");
      lqv = lq.min with (item);
      `checkp(lqv, "'{'h2}");
    end

    // map method
    q = '{1, 2, 3, 4, 5};
    qv = q.map() with (item * 2);
    `checkp(qv, "'{'h2, 'h4, 'h6, 'h8, 'ha}");
    qv = q.map(x) with (x + x.index);
    `checkp(qv, "'{'h1, 'h3, 'h5, 'h7, 'h9}");

    // Original reproducer for #8827.
    begin
      bit [3:0] q[$];
      bit [3:0] v;
      bit [3:0] p;
      q = '{4'hF, 4'hF, 4'h1};
      v = q.sum();
      p = q.product();
      `checkh(q.sum(), 4'd15);
      `checkh(v, 4'd15);
      `checkh(q.sum() == 4'd15, 1'b1);
      `checkh($bits(q.sum()), 32'd4);
      `checkh(q.product(), 4'd1);
      `checkh(p, 4'd1);
    end

    begin
      int d[3:1];
      int u[1:3];
      int n[-2:1];
      d = '{7, 8, 9};
      u = '{7, 8, 9};
      n = '{4, 5, 6, 7};
      i = d.sum with (item * item.index);
      `checkh(i, 32'd46);
      i = u.sum with (item * item.index);
      `checkh(i, 32'd50);
      i = n.sum with (item * item.index);
      `checkh(i, -32'sd6);
      i = n.sum with (int'(item.index > 0));
      `checkh(i, 32'd1);
      i = n.product with (item.index < 0 ? 2 : 3);
      `checkh(i, 32'd36);
      i = d.product with (item.index);
      `checkh(i, 32'd6);
      i = d.and with (item.index | 4);
      `checkh(i, 32'h4);
      i = n.or with (item.index);
      `checkh(i, 32'hffffffff);
      i = d.xor with (item * item.index);
      `checkh(i, 32'hc);
      i = n.sum with (item);
      `checkh(i, 32'd22);
    end

    begin
      int m[-3:-1];
      real r;
      m = '{1, 2, 3};
      i = m.sum with (int'(item.index > 0));
      `checkh(i, 32'd0);
      r = m.sum with (real'(item.index));
      `checkh(r == -6.0, 1'b1);
      i = m.sum(o) with (o.index + q.sum(p) with (p.index));
      `checkh(i, 32'd24);
    end

    begin
      typedef struct {int val;} s_t;
      s_t s[2:4];
      s[2].val = 5;
      s[3].val = 6;
      s[4].val = 7;
      i = s.sum with (item.val * item.index);
      `checkh(i, 32'd56);
    end

    // Index results and item.index are declared indices, not storage indices
    begin
      int u[1:3];
      int d[3:1];
      int n[-2:0];
      typedef int u_t[1:3];
      u_t ut;
      int m[2:3][4];
      int z[2];
      static int sz[string] = '{"a": 1, "b": 2};
      int qv[$];
      int qi[$];
      u = '{10, 20, 20};
      qi = u.find_index with (item == 20);
      `checkp(qi, "'{'h2, 'h3}");
      qi = u.find_first_index with (item == 20);
      `checkp(qi, "'{'h2}");
      qi = u.find_last_index with (item == 20);
      `checkp(qi, "'{'h3}");
      qi = u.unique_index;
      qi.sort;
      `checkp(qi, "'{'h1, 'h2}");
      qi = u.find_index with (item.index == 2);
      `checkp(qi, "'{'h2}");
      qv = u.find with (item.index == 1);
      `checkp(qv, "'{'ha}");
      qv = u.map with (item.index);
      `checkp(qv, "'{'h1, 'h2, 'h3}");
      d = '{10, 20, 30};
      qi = d.find_index with (item == 30);
      `checkp(qi, "'{'h1}");
      n = '{5, 6, 6};
      qi = n.find_index with (item == 6);
      `checkp(qi, "'{'hffffffff, 'h0}");
      qi = n.find_index with (item.index == -2);
      `checkp(qi, "'{'hfffffffe}");
      // A negative index is negative (IEEE 1800-2023 7.12.4)
      qi = n.find_index with (item.index < 0);
      `checkp(qi, "'{'hfffffffe, 'hffffffff}");
      qv = n.min with (item.index);
      `checkp(qv, "'{'h5}");
      m[3][0] = 7;
      qi = m.find_index with (item[0] == 7);
      `checkp(qi, "'{'h3}");
      // The index of an enclosing 'with'
      qi = u.find_index (a) with (z.sum (b) with (a.index) == 4);
      `checkp(qi, "'{'h2}");
      qi = u.find_index (a) with (sz.sum (b) with (a.index) == 4);
      `checkp(qi, "'{'h2}");
      begin
        static byte b[1:3] = '{8'd1, 8'd2, 8'd3};
        qi = b.find_index with (item == 8'd2);
        `checkp(qi, "'{'h2}");
      end
      // Through a typedef
      ut = '{10, 20, 30};
      qi = ut.find_index with (item == 30);
      `checkp(qi, "'{'h3}");
      // item.index widens in a wider context as an int does
      qi = u.find_index with (item.index * 64'h1_0000_0000 == 64'h2_0000_0000);
      `checkp(qi, "'{'h2}");
      qi = u.find_index with (longint'(item.index) == 64'd3);
      `checkp(qi, "'{'h3}");
      begin
        // item.index is extended as an int, as for a zero-based array
        int m[-2:1];
        int md[1:-2];
        m = '{5, 7, 6, 8};
        md = '{8, 6, 7, 5};
        // verilator lint_off WIDTHEXPAND
        qi = m.find_index with (item.index + 64'd0 == 64'd0);
        `checkp(qi, "'{'h0}");
        qi = m.find_index with (item.index + 64'd0 == 64'd1);
        `checkp(qi, "'{'h1}");
        qv = m.min with (item.index + 64'h0);
        `checkh(qv[0], 6);
        qi = m.find_index with (item.index + 33'd0 == 33'd1);
        `checkp(qi, "'{'h1}");
        qi = m.find_index with (item.index + 33'd0 == 33'h0_ffff_ffff);
        `checkp(qi, "'{'hffffffff}");
        qi = md.find_index with (item.index + 64'd0 == 64'd1);
        `checkp(qi, "'{'h1}");
        qv = md.min with (item.index + 64'h0);
        `checkh(qv[0], 6);
        // verilator lint_on WIDTHEXPAND
      end

    end

    // Reductions without 'with' return the element type (IEEE 1800-2023 7.12.3)
    begin
      typedef bit [6:0] elem_t;
      localparam bit [6:0] P[3] = '{100, 100, 1};
      localparam int PSUM = int'(P.sum());
      elem_t f[3:1];
      elem_t d[];
      elem_t q[$];
      elem_t a[int];
      f = '{100, 100, 1};
      d = '{100, 100, 1};
      q = '{100, 100, 1};
      a = '{1: 100, 2: 100, 3: 1};
      `checkh(int'(f.sum()), 73);
      `checkh($bits(f.sum()), 7);
      `checkh(int'(f.product()), 16);
      `checkh(PSUM, 73);
      `checkh(int'(f.sum()), int'(d.sum()));
      `checkh(int'(f.sum()), int'(q.sum()));
      `checkh(int'(f.sum()), int'(a.sum()));
      `checkh(int'(f.product()), int'(d.product()));
      `checkh(int'(f.product()), int'(q.product()));
      `checkh(f.sum() with (int'(item)), 201);
    end
    begin
      byte s[3];
      byte b[2];
      s = '{-100, -100, -100};
      `checkh(int'(s.sum()), -44);
      b = '{-2, 1};
      `checkh(int'(b.or()), -1);
      `checkh(int'(b.and()), 0);
      `checkh(int'(b.xor()), -1);
    end
    begin
      bit [64:0] w[2];
      w = '{'1, 2};
      `checkh(96'(w.sum()), 96'h1);
      `checkh(96'(w.product()), 96'h1_ffff_ffff_ffff_fffe);
    end
    begin
      typedef enum bit [1:0] {E0, E1, E2, E3} enum_t;
      enum_t e[3];
      enum_t ev;
      e = '{E3, E2, E1};
      ev = e.sum();
      `checkh(ev, E2);
      `checkh(int'(e.sum()), 2);
    end
    begin
      typedef struct packed {
        bit [2:0] hi;
        bit [3:0] lo;
      } struct_t;
      struct_t ps[3];
      ps = '{'{7, 15}, '{7, 15}, '{0, 2}};
      `checkh(int'(ps.sum()), 0);
    end
    begin
      bit [6:0] m[2][1:3];
      m = '{'{1, 1, 1}, '{100, 100, 1}};
      `checkh(int'(m[1].sum()), 73);
    end
    // A reduction as a self-determined operand of a logical operator, ?: and if
    begin
      bit b[3];
      bit [6:0] m[2];
      bit r;
      b = '{1'b0, 1'b1, 1'b0};
      m = '{7'd100, 7'd28};
      r = b.or() && b.xor();
      `checkh(r, 1'b1);
      r = b.and() || !b.or();
      `checkh(r, 1'b0);
      r = !b.and();
      `checkh(r, 1'b1);
      r = b.sum() -> b.product();
      `checkh(r, 1'b0);
      `checkh(b.or() ? 7'd5 : 7'd6, 7'd5);
      // A multi-bit value as a logical operand
      // verilator lint_off WIDTHTRUNC
      if (m.sum() || m.and()) r = 1;
      else r = 0;
      `checkh(r, 1'b1);
      if (m.sum() && m.and()) r = 1;
      else r = 0;
      `checkh(r, 1'b0);
      r = m.or() && m.xor() && !m.sum();
      `checkh(r, 1'b1);
      `checkh(m.product() ? 7'd3 : 7'd4, 7'd3);
      // verilator lint_on WIDTHTRUNC
    end

    // Descending sorts of a fixed-size array of values wider than 64 bits
    begin
      bit [69:0] w[3];
      w = '{70'h5, 70'h20_0000_0000_0000_0003, 70'h7};
      w.rsort;
      `checkh(w[0], 70'h20_0000_0000_0000_0003);
      `checkh(w[1], 70'h7);
      `checkh(w[2], 70'h5);
      w.rsort with (~item);
      `checkh(w[0], 70'h5);
      `checkh(w[1], 70'h7);
      `checkh(w[2], 70'h20_0000_0000_0000_0003);
    end
    begin
      bit signed [64:0] sw[3];
      sw = '{65'sd5, -65'sd3, 65'sd7};
      sw.rsort;
      `checkh(sw[0], 65'sd7);
      `checkh(sw[1], 65'sd5);
      `checkh(sw[2], -65'sd3);
      sw.rsort with (-item);
      `checkh(sw[0], -65'sd3);
      `checkh(sw[1], 65'sd5);
      `checkh(sw[2], 65'sd7);
    end

    begin
      // The first element of a descending array is that of its left bound
      typedef int d_t[5:3];
      int da[2:0];
      int db[3:1];
      d_t dt;
      int dqi[$];
      int dqv[$];
      da = '{6, 9, 7};
      dqi = da.find_first_index with (item != 9);
      `checkp(dqi, "'{'h2}");
      dqi = da.find_last_index with (item != 9);
      `checkp(dqi, "'{'h0}");
      dqv = da.find_first with (item != 9);
      `checkp(dqv, "'{'h6}");
      dqv = da.find_last with (item != 9);
      `checkp(dqv, "'{'h7}");
      db = '{11, 4, 13};
      dqi = db.find_first_index with (item != 4);
      `checkp(dqi, "'{'h3}");
      dqi = db.find_last_index with (item != 4);
      `checkp(dqi, "'{'h1}");
      dqi = db.find_first_index with (item.index < 3);
      `checkp(dqi, "'{'h2}");
      dt = '{8, 2, 5};
      dqi = dt.find_first_index with (item < 6);
      `checkp(dqi, "'{'h4}");
      dqv = dt.find_last with (item < 6);
      `checkp(dqv, "'{'h5}");
    end

    begin
      // A NaN is equal to no value, so is unique
      real nan;
      real rf[3];
      real rfv[$];
      int nfi[$];
      int f[3];
      int fv[$];
      real rd[3:1];
      real ra[1:3];
      nan = $bitstoreal(64'hfff8_0000_0000_0000);
      rf = '{nan, nan, 6.25};
      rfv = rf.unique;
      `checkh(rfv.size(), 3);
      `checkh(rfv.find with (item == 6.25).size(), 1);
      nfi = rf.unique_index;
      nfi.sort;
      `checkh(nfi.size(), 3);
      `checkh(nfi[0], 'h0);
      `checkh(nfi[1], 'h1);
      `checkh(nfi[2], 'h2);
      f = '{4, 7, 9};
      fv = f.unique with (item < 8 ? nan : 2.5);
      fv.sort;
      `checkh(fv.size(), 3);
      `checkh(fv[0], 'h4);
      `checkh(fv[1], 'h7);
      `checkh(fv[2], 'h9);
      nfi = f.unique_index with (item < 8 ? nan : 2.5);
      nfi.sort;
      `checkh(nfi.size(), 3);
      `checkh(nfi[0], 'h0);
      `checkh(nfi[1], 'h1);
      `checkh(nfi[2], 'h2);
      ra = '{nan, 1.0, nan};
      rfv = ra.unique;
      `checkh(rfv.size(), 3);
      nfi = ra.unique_index;
      nfi.sort;
      `checkh(nfi.size(), 3);
      `checkh(nfi[0], 'h1);
      `checkh(nfi[1], 'h2);
      `checkh(nfi[2], 'h3);
      rd = '{nan, 2.0, 2.0};
      rfv = rd.unique;
      `checkh(rfv.size(), 2);
      `checkh(rfv.find with (item != item).size(), 1);
    end
    // Test: unpacked array equality of iterator elements (IEEE 1800-2023 7.4.6, 7.12)
    for (int cyc = 1; cyc < 6; ++cyc) begin
      typedef bit [14:0] pair_t[3:1];
      pair_t fa[4];
      pair_t da[];
      pair_t qa[$];
      pair_t aa[int];
      pair_t k;
      pair_t qv[$];
      int qi[$];
      k = '{15'(cyc), 15'(cyc * 3), 15'(7)};
      foreach (fa[i]) fa[i] = (i % 2 == 0) ? k : '{15'(cyc + i), 15'(i), 15'(7)};
      da = new[3];
      foreach (da[i]) da[i] = fa[i];
      qa = '{fa[1], fa[2]};
      aa.delete();
      aa[cyc] = fa[1];
      aa[-cyc] = fa[2];
      qv = fa.find with (item == k);
      `checkh(qv.size(), 2);
      `checkh(qv[0] == k, 1'b1);
      qi = fa.find_index with (item != k);
      qi.sort;
      `checkp(qi, "'{'h1, 'h3}");
      qi = fa.find_index with (k === item);
      qi.sort;
      `checkp(qi, "'{'h0, 'h2}");
      qi = fa.find_last_index(x) with (x !== k);
      `checkp(qi, "'{'h3}");
      `checkh(fa.sum with (int'(item == k)), 2);
      qi = da.find_index with (item == k);
      qi.sort;
      `checkp(qi, "'{'h0, 'h2}");
      qv = qa.find_first with (item == k);
      `checkh(qv.size(), 1);
      `checkh(qv[0] == fa[2], 1'b1);
      qi = aa.find_index with (item == k);
      `checkh(qi.size(), 1);
      `checkh(qi[0], -cyc);
    end
    begin
      int g[2][1:0][2];
      int gk[1:0][2];
      int qi[$];
      g[0] = '{'{1, 2}, '{3, 4}};
      g[1] = '{'{1, 2}, '{3, 5}};
      gk = '{'{1, 2}, '{3, 5}};
      qi = g.find_index with (item == gk);
      `checkp(qi, "'{'h1}");
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
