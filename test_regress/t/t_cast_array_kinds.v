// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkp(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%p exp=%p\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%0d exp=%0d\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d: got=%f exp=%f\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkall(gotv,expv) do begin `checkd(gotv.size(), expv.size()); foreach (expv[k__]) `checkd(gotv[k__], expv[k__]); end while(0);
`define checkeach(gotv,expv) do foreach (expv[k__]) `checkp(gotv[k__], expv[k__]) while(0);
// verilog_format: on

// Static cast between assignment compatible unpacked array kinds (IEEE 1800-2023 6.24.1, 7.6)
module t;

  typedef bit [6:0] q_t[$];
  typedef bit [6:0] d_t[];

  class Item;
  endclass

  initial begin
    begin
      bit [6:0] d[];
      q_t q;
      d = new[2];
      d[0] = 7'h11;
      d[1] = 7'h22;
      q = q_t'(d);
      `checkd(q.size(), 2);
      `checkd(q[1], 7'h22);
      `checkd(q_t'(d) == q, 1'b1);
      q.push_back(7'h33);
      `checkd(q_t'(d) != q, 1'b1);
    end
    begin
      bit [6:0] q[$];
      d_t d;
      d_t exp;
      exp = '{7'h1, 7'h2, 7'h3};
      q = '{7'h1, 7'h2, 7'h3};
      d = d_t'(q);
      `checkp(d, exp);
      `checkd(d_t'(q) == d, 1'b1);
    end
    begin
      bit [6:0] f[1:3];
      bit [6:0] g[0:2];
      q_t q;
      d_t d;
      q_t expf;
      d_t expg;
      expf = '{7'h4, 7'h5, 7'h6};
      expg = '{7'h7, 7'h8, 7'h9};
      f = '{7'h4, 7'h5, 7'h6};
      g = '{7'h7, 7'h8, 7'h9};
      q = q_t'(f);
      `checkp(q, expf);
      d = d_t'(g);
      `checkp(d, expg);
      `checkd(d_t'(g) == expg, 1'b1);
      `checkd(q_t'(f) == expf, 1'b1);
      `checkd(q_t'(f) != q_t'(g), 1'b1);
    end
    begin
      // Elements in left-to-right order (IEEE 1800-2023 7.6)
      bit [6:0] f[3:1];
      q_t q;
      d_t d;
      q_t exp;
      exp = '{7'h4, 7'h5, 7'h6};
      f = '{7'h4, 7'h5, 7'h6};
      q = q_t'(f);
      `checkp(q, exp);
      `checkd(q[0], 7'h4);
      d = f;
      `checkd(d[0], 7'h4);
      `checkd(d[2], 7'h6);
    end
    begin
      // A method writing the value of a cast writes a copy of the operand
      // (IEEE 1800-2023 6.24.1)
      typedef bit [6:0] w_t[*];
      typedef bit [6:0] a_t[int];
      bit [6:0] lfsr;
      lfsr = 7'h5b;
      for (int i = 0; i < 5; ++i) begin
        bit [6:0] a, b, c;
        d_t d, oldd;
        w_t w, oldw;
        a_t aa, olda;
        a = lfsr;
        lfsr = {lfsr[5:0], lfsr[6] ^ lfsr[5]};
        b = lfsr;
        lfsr = {lfsr[5:0], lfsr[6] ^ lfsr[5]};
        c = lfsr;
        lfsr = {lfsr[5:0], lfsr[6] ^ lfsr[5]};
        d = '{a, b, c};
        w[1] = a;
        w[2] = b;
        w[3] = c;
        aa[3] = a;
        aa[6] = b;
        aa[9] = c;
        oldd = d;
        oldw = w;
        olda = aa;
        d_t'(d).sort();
        `checkall(d, oldd);
        d_t'(d).reverse();
        `checkall(d, oldd);
        w_t'(w).delete(2);
        `checkd(w.num(), oldw.num());
        for (int k = 1; k < 4; ++k) `checkd(w[k], oldw[k]);
        a_t'(aa).delete(6);
        `checkd(aa.num(), olda.num());
        foreach (olda[k]) `checkd(aa[k], olda[k]);
        a_t'(aa).delete();
        `checkd(aa.num(), olda.num());
        foreach (olda[k]) `checkd(aa[k], olda[k]);
      end
    end
    begin
      // Also of a fixed-size array, of elements of any type
      typedef bit [6:0] f_t[3:1];
      typedef bit [6:0] g_t[2:4];
      typedef bit [64:0] w_t[3];
      typedef string s_t[3];
      typedef real r_t[3];
      typedef Item h_t[2];
      bit [6:0] lfsr;
      lfsr = 7'h2d;
      for (int i = 0; i < 5; ++i) begin
        bit [6:0] a, b, c;
        f_t f, oldf;
        g_t g, oldg;
        w_t w, oldw;
        s_t s, olds;
        r_t r, oldr;
        h_t h, oldh;
        a = lfsr;
        lfsr = {lfsr[5:0], lfsr[6] ^ lfsr[5]};
        b = lfsr;
        lfsr = {lfsr[5:0], lfsr[6] ^ lfsr[5]};
        c = lfsr;
        lfsr = {lfsr[5:0], lfsr[6] ^ lfsr[5]};
        f = '{a, b, c};
        g = '{a, b, c};
        w = '{{a, 58'(b)}, {b, 58'(c)}, {c, 58'(a)}};
        s = '{$sformatf("%0d", c), $sformatf("%0d", a), $sformatf("%0d", b)};
        r = '{real'(c) / 2.0, real'(a), real'(b)};
        h[0] = new;
        h[1] = new;
        oldf = f;
        oldg = g;
        oldw = w;
        olds = s;
        oldr = r;
        oldh = h;
        f_t'(f).sort();
        `checkeach(f, oldf);
        g_t'(g).reverse();
        `checkeach(g, oldg);
        w_t'(w).reverse();
        `checkeach(w, oldw);
        s_t'(s).sort();
        `checkeach(s, olds);
        r_t'(r).rsort();
        foreach (oldr[k]) `checkr(r[k], oldr[k]);
        h_t'(h).reverse();
        `checkeach(h, oldh);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
