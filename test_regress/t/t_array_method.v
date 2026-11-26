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
    begin
      // rsort and sort of values wider than 64 bits, as elements or keys
      typedef struct packed {
        bit [5:0] hi;
        bit [63:0] lo;
      } wps_t;
      typedef enum bit [69:0] {
        WE_LO = 70'h1,
        WE_MID = 70'h2_0000_0000_0000_0000,
        WE_HI = 70'h3_0000_0000_0000_0000
      } we_t;
      typedef struct {
        bit [69:0] w;
        int k;
      } wst_t;
      bit [69:0] wa[4];
      bit [69:0] wb[4];
      bit [69:0] wn[5:7];
      bit [69:0] wm[3][2];
      bit [69:0] wd[200];
      logic [69:0] wl[3];
      bit signed [64:0] s65[2];
      bit signed [95:0] s96[2];
      bit signed [127:0] s128[2];
      bit signed [160:0] s161[2];
      bit [160:0] u161[2];
      int unsigned nk[5];
      wps_t wps[3];
      we_t we[3];
      wst_t wst[3];
      int cnt[4];
      bit [69:0] base;
      bit [31:0] lfsr;
      bit [69:0] wr[16];
      bit [69:0] wx;
      base = 70'h1 << 68;
      wa = '{1, base | 1, 2, 0};
      wa.rsort;
      `checkh(wa[0], base | 1);
      `checkh(wa[1], 70'h2);
      `checkh(wa[2], 70'h1);
      `checkh(wa[3], 70'h0);
      wa = '{1, base | 1, 2, 0};
      wa.rsort with (item ^ 70'h1);
      `checkh(wa[0], base | 1);
      `checkh(wa[1], 70'h2);
      `checkh(wa[2], 70'h0);
      `checkh(wa[3], 70'h1);
      // rsort is sort reversed
      wa = '{base | 5, 7, base | 4, 7};
      wb = wa;
      wa.sort;
      wb.rsort;
      for (int j = 0; j < 4; ++j) `checkh(wb[j], wa[3-j]);
      wn = '{1, base, 2};
      wn.rsort;
      `checkh(wn[5], base);
      `checkh(wn[6], 70'h2);
      `checkh(wn[7], 70'h1);
      // By a wide key of a conditional of a constant and the element
      begin
        bit [69:0] wc[3];
        wc = '{70'h1, 70'h2, 70'h3};
        wc.rsort(x) with (x[1:0] == 2'd2 ? 70'h3f << 64 : x);
        `checkh(wc[0], 70'h2);
        `checkh(wc[1], 70'h3);
        `checkh(wc[2], 70'h1);
      end
      // Of narrow elements by a wide key
      for (int j = 0; j < 5; ++j) nk[j] = j * 5 + 1;
      nk.rsort with ({item[1:0], 70'(item)});
      `checkh(nk[0], 11);
      `checkh(nk[1], 6);
      `checkh(nk[2], 21);
      `checkh(nk[3], 1);
      `checkh(nk[4], 16);
      // Of unpacked struct elements by a wide member
      for (int j = 0; j < 3; ++j) begin
        wst[j].w = base >> j;
        wst[j].k = j;
      end
      wst.rsort with (item.w ^ (70'h3 << 67));
      `checkh(wst[0].k, 2);
      `checkh(wst[1].k, 1);
      `checkh(wst[2].k, 0);
      // Of arrays by a wide element
      for (int j = 0; j < 3; ++j) wm[j][1] = base * 70'(j % 2) + 70'(j);
      wm.rsort with (item[1]);
      `checkh(wm[0][1], base | 1);
      `checkh(wm[1][1], 70'h2);
      `checkh(wm[2][1], 70'h0);
      // Of wide packed structs, enums and four-state values, which have < but not >
      for (int j = 0; j < 3; ++j) wps[j] = '{hi: 6'(j * 2 % 3), lo: 64'(j)};
      wps.rsort;
      `checkh(wps[0].lo, 64'h1);
      `checkh(wps[1].lo, 64'h2);
      `checkh(wps[2].lo, 64'h0);
      we = '{WE_MID, WE_LO, WE_HI};
      we.rsort;
      `checkh(we[0], WE_HI);
      `checkh(we[1], WE_MID);
      `checkh(we[2], WE_LO);
      for (int j = 0; j < 3; ++j) wl[j] = base >> (2 * j);
      wl.rsort with (item >> 1);
      `checkh(wl[0], base);
      `checkh(wl[2], base >> 4);
      // Of runtime values, with many duplicates, in order and with every element kept
      lfsr = 32'hace1;
      cnt = '{0, 0, 0, 0};
      for (int j = 0; j < 200; ++j) begin
        lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
        wd[j] = base * 70'(lfsr[1]) + 70'(lfsr[0]);
        ++cnt[lfsr[1:0]];
      end
      for (int j = 0; j < 4; ++j) `checkh(cnt[j] > 20, 1'b1);
      wd.rsort;
      for (int j = 1; j < 200; ++j) `checkh(wd[j-1] < wd[j], 1'b0);
      for (int j = 0; j < 200; ++j) --cnt[{wd[j][68], wd[j][0]}];
      for (int j = 0; j < 4; ++j) `checkh(cnt[j], 0);
      wd.rsort with (~item);
      for (int j = 1; j < 200; ++j) `checkh(wd[j-1] > wd[j], 1'b0);
      wx = 0;
      for (int j = 0; j < 16; ++j) begin
        lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
        wr[j] = {6'(lfsr >> 7), lfsr ^ 32'h5a5a_5a5a, lfsr};
        wx ^= wr[j];
      end
      wr.rsort;
      for (int j = 1; j < 16; ++j) `checkh(wr[j-1] < wr[j], 1'b0);
      for (int j = 0; j < 16; ++j) wx ^= wr[j];
      `checkh(wx, 70'h0);
      wr.rsort with (item ^ base);
      for (int j = 1; j < 16; ++j) `checkh((wr[j-1] ^ base) < (wr[j] ^ base), 1'b0);
      // Signed elements and keys order by value
      s65 = '{-65'sd1, 65'sd1};
      s65.rsort;
      `checkh(s65[0], 65'sd1);
      `checkh(s65[1], -65'sd1);
      s96 = '{-96'sd1, 96'sd1};
      s96.rsort;
      `checkh(s96[0], 96'sd1);
      `checkh(s96[1], -96'sd1);
      s128 = '{-128'sd1, 128'sd1};
      s128.rsort;
      `checkh(s128[0], 128'sd1);
      `checkh(s128[1], -128'sd1);
      s161 = '{-161'sd1, 161'sd1};
      s161.rsort;
      `checkh(s161[0], 161'sd1);
      `checkh(s161[1], -161'sd1);
      s161.sort;
      `checkh(s161[0], -161'sd1);
      `checkh(s161[1], 161'sd1);
      u161 = '{{161{1'b1}}, 161'd1};
      u161.rsort with ($signed(item));
      `checkh(u161[0], 161'd1);
      `checkh(u161[1], {161{1'b1}});
    end
    begin
      // An integral, real or string key of aggregate elements orders them
      int fa2[3][2];
      string ss[3];
      real rr[3];
      int ka[3];
      int kw[*];
      for (int j = 0; j < 3; ++j) fa2[j] = '{(j * 2) % 3, j};
      fa2.rsort with (item[0]);
      `checkh(fa2[0][1], 1);
      `checkh(fa2[1][1], 2);
      `checkh(fa2[2][1], 0);
      ss = '{"b", "c", "a"};
      ss.rsort;
      `checks(ss[0], "c");
      `checks(ss[2], "a");
      rr = '{0.5, -1.5, 2.5};
      rr.rsort;
      `checkh(rr[0] == 2.5 && rr[2] == -1.5, 1'b1);
      kw[10] = 3;
      kw[20] = 1;
      kw[30] = 2;
      ka = '{10, 20, 30};
      ka.rsort with (kw[item]);
      `checkh(ka[0], 10);
      `checkh(ka[1], 30);
      `checkh(ka[2], 20);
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
    begin
      // Assigned to a wider variable, a reduction wraps at the element width
      bit [64:0] w65[2];
      bit [95:0] w96[2];
      bit [7:0] n8[2];
      bit [95:0] r96;
      bit [127:0] r128;
      bit [15:0] r16;
      w65 = '{'1, 65'd2};
      w96 = '{'1, 96'd2};
      n8 = '{'1, 8'd2};
      // verilator lint_off WIDTHEXPAND
      r96 = w65.sum();
      `checkh(r96, 96'h1);
      r96 = w65.product();
      `checkh(r96, 96'h1_ffff_ffff_ffff_fffe);
      r96 = w65.and();
      `checkh(r96, 96'h2);
      r96 = w65.or();
      `checkh(r96, 96'h1_ffff_ffff_ffff_ffff);
      r96 = w65.xor();
      `checkh(r96, 96'h1_ffff_ffff_ffff_fffd);
      r128 = w96.sum();
      `checkh(r128, 128'h1);
      r128 = w96.product();
      `checkh(r128, 128'hffff_ffff_ffff_ffff_ffff_fffe);
      r16 = n8.sum();
      `checkh(r16, 16'h1);
      r16 = n8.product();
      // verilator lint_on WIDTHEXPAND
      `checkh(r16, 16'hfe);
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

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
