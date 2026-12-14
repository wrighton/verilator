// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

class MapBase;
  int v;
endclass

class MapDerived extends MapBase;
endclass

module t;
  typedef struct {int x, y;} point;
  typedef enum bit [6:0] {
    E0 = 0,
    E1 = 1
  } e_t;

  function automatic int vec_len_squared(point p);
    return p.x * p.x + p.y * p.y;
  endfunction

  initial begin
    int q[int];
    int qe[int];  // Empty
    int qv[$];  // Value returns
    int qi[$];  // Index returns
    int qm[int];  // Map returns
    byte qmb[int];  // Map returns of another type
    e_t qme[int];  // Map returns of an enum type
    string qms[int];  // Map returns of a string type
    logic [7:0] ql[int];  // 4-state values
    logic [7:0] qlm[int];  // Map returns of a 4-state type
    bit[229:0] qw[int]; // Wide values
    bit[229:0] qwe[int]; // Wide values - empty
    bit[229:0] qwv[$];  // Wide values - Value returns
    int qwi[$];  // Wide values - Index returns
    point points_q[int];
    point points_qe[int]; // Empty points
    point points_qv[$];
    point points_qm[int];  // Map returns of an unpacked struct type
    int i;
    bit b;
    bit[229:0] w;

    q = '{10: 1, 11: 2, 12: 2, 13: 4, 14: 3};
    `checkp(q, "'{'ha:'h1, 'hb:'h2, 'hc:'h2, 'hd:'h4, 'he:'h3}");

    qw = '{10: 1, 11: 2, 12: 2, 13: 4, 14: 3};
    `checkp(qw, "'{'ha:'h1, 'hb:'h2, 'hc:'h2, 'hd:'h4, 'he:'h3}");

    // NOT tested: with ... selectors

    //q.sort;  // Not legal on assoc - see t_assoc_meth_bad
    //q.rsort;  // Not legal on assoc - see t_assoc_meth_bad
    //q.reverse;  // Not legal on assoc - see t_assoc_meth_bad
    //q.shuffle;  // Not legal on assoc - see t_assoc_meth_bad

    `checkp(qe, "'{}");
    qv = q.unique;
    `checkp(qv, "'{'h1, 'h2, 'h4, 'h3}");
    qv = qe.unique;
    `checkp(qv, "'{}");

    qwv = qw.unique;
    `checkp(qwv, "'{'h1, 'h2, 'h4, 'h3}");
    qwv = qwe.unique;
    `checkp(qwv, "'{}");

    qi = q.unique_index;
    qi.sort;
    `checkp(qi, "'{'ha, 'hb, 'hd, 'he}");
    qi = qe.unique_index;
    `checkp(qi, "'{}");

    qwi = qw.unique_index;
    qwi.sort;
    `checkp(qwi, "'{'ha, 'hb, 'hd, 'he}");
    qwi = qwe.unique_index;
    `checkp(qwi, "'{}");

    points_q[0] = point'{1, 2};
    points_q[1] = point'{2, 4};
    points_q[5] = point'{1, 4};

    qi = points_qe.unique_index();
    `checkp(qi, "'{}");

    qi = points_q.unique_index();
    `checkh(qi.size, 3);

    qv = q.unique with (item.index > 11);  // item.index is each element's index
    `checkp(qv, "'{'h1, 'h2}");
    points_qv = points_q.unique(p) with (p.x);
    `checkh(points_qv.size, 2);
    qi = points_q.unique_index (p) with (p.x + p.y);
    qi.sort;
    `checkp(qi, "'{'h0, 'h1, 'h5}");

    qi = points_qe.unique_index();
    `checkp(qi, "'{}");

    qi = points_q.unique_index();
    `checkh(qi.size, 3);

    qi = points_q.find_first_index with (item.x == 1);
    `checkp(qi, "'{'h0}");
    qi = points_q.find_first_index with (item.x == 10);
    `checkp(qi, "'{}");
    qi = points_q.find_last_index with (item.x == 1);
    `checkp(qi, "'{'h5}");
    qi = points_q.find_last_index with (item.x == 12);
    `checkp(qi, "'{}");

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
    `checkp(qi, "'{'hb, 'hc}");
    qi = q.find_first_index with (item == 2);
    `checkp(qi, "'{'hb}");
    qi = q.find_last_index with (item == 2);
    `checkp(qi, "'{'hc}");

    qi = q.find_index with (item == 20);
    qi.sort;
    `checkp(qi, "'{}");
    qi = q.find_first_index with (item == 20);
    `checkp(qi, "'{}");
    qi = q.find_last_index with (item == 20);
    `checkp(qi, "'{}");

    qi = q.find_index with (item.index == 12);
    `checkp(qi, "'{'hc}");
    qi = q.find with (item.index == 12);
    `checkp(qi, "'{'h2}");

    qv = q.min;
    `checkp(qv, "'{'h1}");

    qwv = qw.min;
    `checkp(qwv, "'{'h1}");

    points_qv = points_q.min(p) with (p.x + p.y);
    if (points_qv[0].x != 1 || points_qv[0].y != 2) $stop;

    qv = q.max;
    `checkp(qv, "'{'h4}");
    points_qv = points_q.max(p) with (p.x + p.y);
    if (points_qv[0].x != 2 || points_qv[0].y != 4) $stop;

    qv = qe.min;
    `checkp(qv, "'{}");
    qv = qe.min(x) with (x + 1);
    `checkp(qv, "'{}");
    qv = qe.max;
    `checkp(qv, "'{}");
    qv = qe.max(x) with (x + 1);
    `checkp(qv, "'{}");

    // Wide
    qwv = qwe.min;
    `checkp(qwv, "'{}");
    qwv = qwe.max;
    `checkp(qwv, "'{}");

    begin  // item.index has the key type (IEEE 1800-2023 7.12.4)
      int lq[bit [63:0]];
      int sq[string];
      bit [63:0] lqi[$];
      lq = '{64'h1_0000_0000: 7, 5: 9, 64'h2_0000_0005: 8};
      qv = lq.max with (item.index);
      `checkp(qv, "'{'h8}");
      qv = lq.min with (item.index);
      `checkp(qv, "'{'h9}");
      lqi = lq.unique_index with (item.index >> 32);
      `checkp(lqi, "'{'h5, 'h100000000, 'h200000005}");
      sq = '{"bb": 1, "a": 2, "ccc": 3};
      qv = sq.max with (item.index.len());
      `checkp(qv, "'{'h3}");
    end

    // Reduction methods
    i = q.sum;
    `checkh(i, 32'hc);
    i = q.sum with (item + 1);
    `checkh(i, 32'h11);
    i = q.product;
    `checkh(i, 32'h30);
    i = q.product with (item + 1);
    `checkh(i, 32'h168);

    // Wide
    w = qw.sum;
    `checkh(w, 230'hc);
    w = qw.product;
    `checkh(w, 230'h30);

    i = qe.sum;
    `checkh(i, 32'h0);
    i = qe.sum with (item + 1);
    `checkh(i, 32'h0);
    i = qe.product;
    `checkh(i, 32'h0);
    i = qe.product with (item + 1);
    `checkh(i, 32'h0);

    // Wide
    w = qwe.sum;
    `checkh(w, 230'h0);
    w = qwe.product;
    `checkh(w, 230'h0);

    q = '{10: 32'b1100, 11: 32'b1010};
    i = q.and;
    `checkh(i, 32'b1000);
    i = q.and with (item + 1);
    `checkh(i, 32'b1001);
    i = q.or;
    `checkh(i, 32'b1110);
    i = q.or with (item + 1);
    `checkh(i, 32'b1111);
    i = q.xor;
    `checkh(i, 32'b0110);
    i = q.xor with (item + 1);
    `checkh(i, 32'b0110);

    qw = '{10: 230'b1100, 11: 230'b1010};
    w = qw.and;
    `checkh(w, 230'b1000);
    w = qw.or;
    `checkh(w, 230'b1110);
    w = qw.xor;
    `checkh(w, 230'b0110);

    i = qe.and;
    `checkh(i, 32'b0);
    i = qe.and with (item + 1);
    `checkh(i, 32'h0);
    i = qe.or;
    `checkh(i, 32'b0);
    i = qe.or with (item + 1);
    `checkh(i, 32'b0);
    i = qe.xor;
    `checkh(i, 32'b0);
    i = qe.xor with (item + 1);
    `checkh(i, 32'b0);

    // Wide
    w = qwe.and;
    `checkh(w, 230'b0);
    w = qwe.or;
    `checkh(w, 230'b0);
    w = qwe.xor;
    `checkh(w, 230'b0);

    i = q.and();
    `checkh(i, 32'b1000);
    i = q.and() with (item + 1);
    `checkh(i, 32'b1001);
    i = q.or();
    `checkh(i, 32'b1110);
    i = q.or() with (item + 1);
    `checkh(i, 32'b1111);
    i = q.xor();
    `checkh(i, 32'b0110);
    i = q.xor() with (item + 1);
    `checkh(i, 32'b0110);

    // Wide
    w = qw.and();
    `checkh(w, 230'b1000);
    w = qw.or();
    `checkh(w, 230'b1110);
    w = qw.xor();
    `checkh(w, 230'b0110);

    i = qe.and();
    `checkh(i, 32'b0);
    i = qe.or();
    `checkh(i, 32'b0);
    i = qe.xor();
    `checkh(i, 32'b0);

    // Wide
    w = qwe.and();
    `checkh(w, 230'b0);
    w = qwe.or();
    `checkh(w, 230'b0);
    w = qwe.xor();
    `checkh(w, 230'b0);

    q = '{10: 1, 11: 2};
    qe = '{10: 1, 11: 2};
    `checkh(q == qe, 1'b1);
    `checkh(q != qe, 1'b0);

    i = points_q.sum with (vec_len_squared(item));
    `checkh(i, 32'h2a);
    i = points_q.product with (vec_len_squared(item));
    `checkh(i, 32'h6a4);
    b = points_q.sum with (vec_len_squared(item) == 5);
    `checkh(b, 1'b1);
    b = points_q.sum with (vec_len_squared(item) == 0);
    `checkh(b, 1'b0);
    b = points_q.product with (vec_len_squared(item) inside {5, 17});
    `checkh(b, 1'b0);
    b = points_q.sum with (vec_len_squared(item) inside {5, 17, 20});
    `checkh(b, 1'b1);

    // Map method (IEEE 1800-2023 7.12.5), keeping the keys
    q = '{1: 100, 2: 200, 3: 300};
    qm = q.map(el) with (el / 100);
    `checkh(qm.num(), 3);
    `checkh(qm[1], 1);
    `checkh(qm[2], 2);
    `checkh(qm[3], 3);
    qm = q.map(el) with (el.index * 10);
    `checkh(qm.num(), 3);
    `checkh(qm[1], 10);
    `checkh(qm[3], 30);
    qmb = q.map(el) with (byte'(el / 100));
    `checkh(qmb.num(), 3);
    `checkh(qmb[2], 8'd2);
    qme = q.map(el) with (e_t'(el / 100 - 1));
    `checkh(qme[2], E1);
    qms = q.map(el) with ($sformatf("%0d", el));
    `checkh(qms.num(), 3);
    if (qms[3] != "300") $stop;
    ql[1] = 8'h5a;
    qlm = ql.map(el) with (el);
    `checkh(qlm[1], 8'h5a);
    points_q.delete();
    points_q[4] = point'{3, 5};
    points_qm = points_q.map(el) with (el);
    `checkh(points_qm.num(), 1);
    `checkh(points_qm[4].x, 3);
    `checkh(points_qm[4].y, 5);
    // Sparse and negative keys, in index order
    q = '{-5: 1, 7: 2, 1000: 3};
    qm = q.map(el) with (el * 2);
    `checkh(qm.num(), 3);
    `checkh(qm.exists(-5), 1);
    `checkh(qm.exists(1), 0);
    `checkh(qm[-5], 2);
    `checkh(qm[1000], 6);
    i = 7;
    `checkh(qm.next(i), 1);
    `checkh(i, 1000);
    // An empty result replaces every entry
    q.delete();
    qm = q.map(el) with (el);
    `checkh(qm.num(), 0);
    // Values spliced into a concatenation in index order (IEEE 1800-2023 10.10)
    q = '{2: 20, 1: 10};
    qv = {1, q.map(el) with (el + 1), 4};
    `checkh(qv.size(), 4);
    `checkh(qv[1], 11);
    `checkh(qv[2], 21);
    `checkh(qv[3], 4);
    // Chosen by a conditional, each operand giving its values, in both orders
    for (int sel = 0; sel < 2; ++sel) begin
      qv = {1, (sel != 0 ? q.map(el) with (el + 1) : q.map(el) with (el + 2)), 4};
      `checkh(qv.size(), 4);
      `checkh(qv[1], sel != 0 ? 11 : 12);
      `checkh(qv[2], sel != 0 ? 21 : 22);
      `checkh(qv[3], 4);
    end
    begin  // Handles of a derived class, chosen by a conditional, into a queue of the base
      MapDerived dm[int];
      MapDerived dm2[int];
      MapBase bq[$];
      dm[2] = new;
      dm[2].v = 20;
      dm[1] = new;
      dm[1].v = 10;
      dm2[5] = new;
      dm2[5].v = 50;
      for (int sel = 0; sel < 2; ++sel) begin
        bq = {(sel != 0 ? dm.map(el) with (el) : dm2.map(el) with (el))};
        `checkh(bq.size(), sel != 0 ? 2 : 1);
        `checkh(bq[0].v, sel != 0 ? 10 : 50);
      end
    end
    // Chosen by a conditional
    b = qv.size() == 4;
    qm = b ? q.map(el) with (el + 10) : q.map(el) with (el);
    `checkh(qm[2], 30);
    begin  // As a member or element of an associative type (IEEE 1800-2023 10.9, 7.10.2)
      typedef struct {int m[int];} ms_t;
      ms_t ms;
      int qq[$][int];
      int fm[2];
      int fm4[4];
      int fe[2][int];
      q = '{2: 20, 1: 10};
      ms = '{m: q.map(el) with (el + 1)};
      `checkh(ms.m.num(), 2);
      `checkh(ms.m[2], 21);
      qq = '{2{q.map(el) with (el + 1)}};
      `checkh(qq.size(), 2);
      `checkh(qq[1][1], 11);
      qq = '{q.map(el) with (el + 1)};
      qq.push_back(q.map(el) with (el + 2));
      qq.push_front(q.map(el) with (el + 3));
      qq.insert(1, q.map(el) with (el + 4));
      `checkh(qq.size(), 4);
      `checkh(qq[0][1], 13);
      `checkh(qq[1][2], 24);
      `checkh(qq[2][1], 11);
      `checkh(qq[3][2], 22);
      // Values in a fixed-size array concatenation, in index order (IEEE 1800-2023 10.10)
      fm = {q.map(el) with (el + 1)};
      `checkh(fm[0], 11);
      `checkh(fm[1], 21);
      fm4 = {7, q.map(el) with (el + 1), 8};
      `checkh(fm4[0], 7);
      `checkh(fm4[1], 11);
      `checkh(fm4[2], 21);
      `checkh(fm4[3], 8);
      for (int sel = 0; sel < 2; ++sel) begin
        fm4 = {2, (sel != 0 ? q.map(el) with (el + 1) : q.map(el) with (el)), 5};
        `checkh(fm4[0], 2);
        `checkh(fm4[1], sel != 0 ? 11 : 10);
        `checkh(fm4[2], sel != 0 ? 21 : 20);
        `checkh(fm4[3], 5);
      end
      // Or as an element of an associative element type
      fe = {q.map(el) with (el + 1), q};
      `checkh(fe[0].num(), 2);
      `checkh(fe[0][2], 21);
      `checkh(fe[1][1], 10);
    end

    begin  // Signed keys are ordered as signed numbers (IEEE 1800-2023 7.8.4)
      int sq[int];
      typedef shortint key_t;
      typedef enum {NEG = -2, ZERO = 0, POS = 2} enum_t;
      int bq[byte];
      int tq[key_t];
      int eq[enum_t];
      int nq[bit signed [4:0]];
      int wq[bit signed [69:0]];
      int k;
      bit signed [69:0] wk;
      sq = '{1: 1, -1: 2, -5: 3};
      `checkp(sq, "'{'hfffffffb:'h3, 'hffffffff:'h2, 'h1:'h1}");
      qi = sq.find_index with (1);
      `checkp(qi, "'{'hfffffffb, 'hffffffff, 'h1}");
      `checkh(sq.first(k), 1);
      `checkh(k, -5);
      `checkh(sq.next(k), 1);
      `checkh(k, -1);
      `checkh(sq.last(k), 1);
      `checkh(k, 1);
      `checkh(sq.prev(k), 1);
      `checkh(k, -1);
      bq[1] = 1;
      bq[-1] = 2;
      bq[-128] = 3;
      `checkp(bq, "'{'h80:'h3, 'hff:'h2, 'h1:'h1}");
      tq[1] = 1;
      tq[-1] = 2;
      `checkp(tq, "'{'hffff:'h2, 'h1:'h1}");
      eq[POS] = 1;
      eq[NEG] = 2;
      eq[ZERO] = 3;
      qv = eq.find with (1);
      `checkp(qv, "'{'h2, 'h3, 'h1}");
      nq[5'sd15] = 1;
      nq[-5'sd16] = 2;
      nq[5'sd0] = 3;
      `checkp(nq, "'{'h10:'h2, 'h0:'h3, 'hf:'h1}");
      wq[70'sd3] = 1;
      wq[-70'sd2] = 2;
      wq[70'sd0] = 3;
      `checkh(wq.first(wk), 1);
      `checkh(wk, -70'sd2);
      `checkh(wq.last(wk), 1);
      `checkh(wk, 70'sd3);
    end

    begin
      // A NaN is equal to no value, so is unique
      real nan;
      real ra[int];
      real rav[$];
      int nai[$];
      nan = $bitstoreal(64'h7ff8_0000_0000_0000);
      ra[3] = nan;
      ra[5] = nan;
      ra[9] = 0.5;
      rav = ra.unique;
      `checkh(rav.size(), 3);
      `checkh(rav.find with (item == 0.5).size(), 1);
      rav = ra.unique with (item);
      `checkh(rav.size(), 3);
      nai = ra.unique_index;
      nai.sort;
      `checkh(nai.size(), 3);
      `checkh(nai[0], 'h3);
      `checkh(nai[1], 'h5);
      `checkh(nai[2], 'h9);
      nai = ra.unique_index with (item);
      nai.sort;
      `checkh(nai.size(), 3);
      `checkh(nai[0], 'h3);
      `checkh(nai[1], 'h5);
      `checkh(nai[2], 'h9);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
