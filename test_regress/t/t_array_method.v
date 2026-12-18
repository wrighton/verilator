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
