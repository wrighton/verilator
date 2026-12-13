// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2019 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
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
    `checks($typename(q.find_first_index with (item == 2)), "int$[$]");
    `checks($typename(q.unique_index), "int$[$]");
    `checkh(q.sum with (int'(item.index - 9 < 0)), 5);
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
    // One element of each 'with' value, of any of its elements
    qv = q.unique with (item.index / 2);
    `checkh(qv.size(), 3);
    `checkh((5 inside {qv}) != (4 inside {qv}), 1'b1);
    `checkh((3 inside {qv}) != (2 inside {qv}), 1'b1);
    `checkh(1 inside {qv}, 1'b1);
    begin
      byte bq[3];
      byte bqv[$];
      bq = '{1, 1, 1};
      bqv = bq.unique with (item.index * 256);
      `checkp(bqv, "'{'h1, 'h1, 'h1}");
      qi = bq.unique_index with (item.index * 256);
      qi.sort;
      `checkp(qi, "'{'h0, 'h1, 'h2}");
    end
    begin
      // Of other element types
      typedef struct {
        int k;
        string s;
      } st_t;
      bit [64:0] wq[3];
      bit [64:0] wqv[$];
      string sq[3];
      string sqv[$];
      st_t stq[3];
      st_t stqv[$];
      int dq[];
      int dqv[$];
      wq = '{65'h1_0000_0000_0000_0001, 65'h2, 65'h1_0000_0000_0000_0000};
      wqv = wq.max with (item);
      `checkh(wqv[0], 65'h1_0000_0000_0000_0001);
      wqv = wq.min with (item.index);
      `checkh(wqv[0], 65'h1_0000_0000_0000_0001);
      sq = '{"bb", "a", "ccc"};
      sqv = sq.max with (item.len());
      `checks(sqv[0], "ccc");
      sqv = sq.min with (item.index);
      `checks(sqv[0], "bb");
      stq[0].k = 7;
      stq[1].k = 3;
      stq[2].k = 5;
      stqv = stq.min with (item.k);
      `checkh(stqv[0].k, 3);
      stqv = stq.max with (item.index);
      `checkh(stqv[0].k, 5);
      dq = '{7, 9, 4, 6};
      `checkh(dq.sum with (item.index), 6);
      dqv = dq.max with (item.index);
      `checkh(dqv[0], 6);
      dqv = dq.unique with (item.index / 3);
      `checkh(dqv.size(), 2);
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

    // Index results and item.index are the declared indices
    begin
      int u[1:3];
      int d[3:1];
      int n[-2:0];
      typedef int u_t[1:3];
      u_t ut;
      int m[2:3][4];
      int z[2];
      int v[-5:-4];
      static int sz[string] = '{"a": 1, "b": 2};
      int qv[$];
      int qi[$];
      u = '{10, 20, 20};
      qi = u.find_index with (item == 20);
      qi.sort;
      `checkp(qi, "'{'h2, 'h3}");
      qi = u.find_first_index with (item == 20);
      `checkp(qi, "'{'h2}");
      qi = u.find_last_index with (item == 20);
      `checkp(qi, "'{'h3}");
      qi = u.unique_index;
      `checkh(qi.size(), 2);
      `checkh(1 inside {qi}, 1'b1);
      `checkh((2 inside {qi}) != (3 inside {qi}), 1'b1);
      qi = u.unique_index with (item);
      `checkh(qi.size(), 2);
      `checkh(1 inside {qi}, 1'b1);
      `checkh((2 inside {qi}) != (3 inside {qi}), 1'b1);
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
      `checkh(qi.size(), 2);
      `checkh(-1 inside {qi} && 0 inside {qi}, 1'b1);
      qi = n.find_index with (item.index == -2);
      `checkp(qi, "'{'hfffffffe}");
      m[3][0] = 7;
      qi = m.find_index with (item[0] == 7);
      `checkp(qi, "'{'h3}");
      // The index of an enclosing 'with'
      qi = u.find_index (a) with (z.sum (b) with (a.index) == 4);
      `checkp(qi, "'{'h2}");
      qi = u.find_index (a) with (sz.sum (b) with (a.index) == 4);
      `checkp(qi, "'{'h2}");
      // The index of a 'with' after an inner 'with' of the same name
      qi = u.find_index with (v.sum with (item.index) == -9 && item.index == 2);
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
      // item.index is an int
      qv = u.find with (item.index - 4 < 0);
      `checkh(qv.size(), 3);
      qi = n.find_index with (item.index < 0);
      `checkh(qi.size(), 2);
      qv = u.map with (item.index - 4);
      `checkp(qv, "'{'hfffffffd, 'hfffffffe, 'hffffffff}");
      qi = u.find_index with (item.index * 64'h1_0000_0000 == 64'h2_0000_0000);
      `checkp(qi, "'{'h2}");
      qi = u.find_index with (longint'(item.index) == 64'd3);
      `checkp(qi, "'{'h3}");
      // Reductions and extremes of declared indices
      `checkh(u.sum with (item.index), 6);
      `checkh(u.sum with (int'(item.index == 0)), 0);
      `checkh(d.sum with (item.index), 6);
      `checkh(n.sum with (item.index), -3);
      qv = d.min with (item.index);
      `checkp(qv, "'{'h1e}");
      qv = n.max with (item.index);
      `checkp(qv, "'{'h6}");
      begin
        int sb[-1:0];
        int sbv[$];
        sb = '{10, 20};
        sbv = sb.min with (item.index);
        `checkh(sbv[0], 10);
        sbv = sb.max with (item.index);
        `checkh(sbv[0], 20);
      end
      // sort and rsort key each element by its own declared index (IEEE 1800-2023 7.12.2)
      u = '{1, 3, 2};
      u.sort with ((item.index == 1 && item > 1) ? -item : item);
      `checkp(u, "'{'h1, 'h2, 'h3}");
      u = '{3, 1, 2};
      u.rsort with ((item.index == 1 && item < 3) ? -item : item);
      `checkp(u, "'{'h3, 'h2, 'h1}");
      u = '{10, 20, 30};
      u.sort with (-item.index);
      `checkp(u, "'{'h1e, 'h14, 'ha}");
      u = '{10, 30, 20};
      u.rsort with (item.index == 2 ? 0 : item);
      `checkp(u, "'{'h14, 'ha, 'h1e}");
      u = '{10, 30, 20};
      u.sort with (-item);
      `checkp(u, "'{'h1e, 'h14, 'ha}");
      u.rsort with (-item);
      `checkp(u, "'{'ha, 'h14, 'h1e}");
      // Keyed by item.index, a descending range sorts from its left index
      d = '{4, 14, 24};
      d.rsort with (item.index);
      `checkh({d[3], d[2], d[1]}, {32'd4, 32'd14, 32'd24});
      d = '{10, 30, 20};
      d.sort with (item.index);
      `checkh({d[3], d[2], d[1]}, {32'd20, 32'd30, 32'd10});
      z = '{5, 6};
      z.sort with (-item.index);
      `checkp(z, "'{'h6, 'h5}");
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
      nan = $bitstoreal(64'hfff8_0000_0000_0000);
      rf = '{nan, nan, 6.25};
      rfv = rf.unique;
      `checkh(rfv.size(), 3);
      `checkh(rfv.find with (item == 6.25).size(), 1);
      nfi = rf.unique_index;
      nfi.sort;
      `checkp(nfi, "'{'h0, 'h1, 'h2}");
      f = '{4, 7, 9};
      fv = f.unique with (item < 8 ? nan : 2.5);
      fv.sort;
      `checkp(fv, "'{'h4, 'h7, 'h9}");
      nfi = f.unique_index with (item < 8 ? nan : 2.5);
      nfi.sort;
      `checkp(nfi, "'{'h0, 'h1, 'h2}");
      fv = f.unique with (real'(item) / 8.0);
      `checkh(fv.size(), 3);
      rd = '{nan, 2.0, 2.0};
      rfv = rd.unique;
      `checkh(rfv.size(), 2);
      `checkh(rfv.find with (item != item).size(), 1);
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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
