// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Sums of many elements that constraints keep in a small range
class Flags;
  rand int v[64];
  constraint c_range {foreach (v[i]) v[i] inside {[0 : 1]};}
endclass

class Holder;
  rand Flags f;
  rand int n;
  int k;
  constraint c_sum {
    f.v.sum() == n;
    n == k;
  }
  function new;
    f = new;
  endfunction
endclass

class Own;
  rand int v[64];
  rand int n;
  int k;
  constraint c_range {foreach (v[i]) v[i] inside {[0 : 3]};}
  constraint c_sum {
    v.sum() == n;
    n == k;
  }
endclass

// Of bits, a sum in a wider context is of zero extensions
// verilator lint_off WIDTHEXPAND
class Bits;
  rand bit b[32];
  rand int n;
  int k;
  constraint c_sum {
    n == (
      b[0] + b[1] + b[2] + b[3] + b[4] + b[5] + b[6] + b[7] +
      b[8] + b[9] + b[10] + b[11] + b[12] + b[13] + b[14] + b[15] +
      b[16] + b[17] + b[18] + b[19] + b[20] + b[21] + b[22] + b[23] +
      b[24] + b[25] + b[26] + b[27] + b[28] + b[29] + b[30] + b[31]
    );
    n == k;
  }
endclass
// verilator lint_on WIDTHEXPAND

// Many such sums at once, of many elements each, most of them held at 0
class Many;
  rand int unsigned fa[64];
  rand int unsigned fb[64];
  rand int unsigned fc[64];
  rand int unsigned fd[64];
  rand int unsigned fe[64];
  rand int unsigned ff[64];
  rand int unsigned na, nb, nc, nd, ne, nf;
  constraint c_range {
    foreach (fa[i]) fa[i] inside {[0 : 1]};
    foreach (fb[i]) fb[i] inside {[0 : 1]};
    foreach (fc[i]) fc[i] inside {[0 : 1]};
    foreach (fd[i]) fd[i] inside {[0 : 1]};
    foreach (fe[i]) fe[i] inside {[0 : 1]};
    foreach (ff[i]) ff[i] inside {[0 : 1]};
  }
  constraint c_sum {
    fa.sum() == na;
    fb.sum() == nb;
    fc.sum() == nc;
    fd.sum() == nd;
    fe.sum() == ne;
    ff.sum() == nf;
    na == 0;
    nb == 0;
    nc == 0;
    nd == 0;
    ne == 0;
    nf inside {[1 : 3]};
  }
endclass

// Sums over elements with 'with' of values widened to the sum's width, as of '32'(item)'
class WithWide;
  rand bit [15:0] a[64];
  int k;
  constraint c_range {foreach (a[i]) a[i] inside {[1 : 31]};}
  constraint c_sum {a.sum() with (32'(item)) == k;}
endclass

class WithSigned;
  rand byte s[40];
  int k;
  constraint c_sum {s.sum() with (int'(item)) == k;}
endclass

// A sum narrower than its total can reach wraps
class WithWrap;
  rand bit [7:0] w[40];
  constraint c_range {foreach (w[i]) w[i] >= 8'd200;}
  constraint c_sum {w.sum() with (9'(item)) == 9'd5;}
endclass

class WithCount;
  rand bit [3:0] c[50];
  int k;
  constraint c_sum {c.sum() with (int'(item > 4'd7)) == k;}
endclass

class WithDyn;
  rand bit [5:0] d[];
  bit [15:0] k;
  constraint c_sum {d.sum() with (16'(item)) == k;}
endclass

module t;
  function automatic int sumHolder(Holder h);
    int s = 0;
    foreach (h.f.v[i]) begin
      if (h.f.v[i] < 0 || h.f.v[i] > 1) `stop;
      s += h.f.v[i];
    end
    return s;
  endfunction
  function automatic int sumBits(Bits b);
    int s = 0;
    foreach (b.b[i]) s += int'(b.b[i]);
    return s;
  endfunction
  function automatic int sumOwn(Own o, int hi);
    int s = 0;
    foreach (o.v[i]) begin
      if (o.v[i] < 0 || o.v[i] > hi) `stop;
      s += o.v[i];
    end
    return s;
  endfunction

  initial begin
    Holder h;
    Own o;
    Bits b;
    int ok;
    h = new;
    o = new;
    b = new;
    // The bounds of the sum, and past them
    foreach (h.f.v[k]) begin
      if (k == 0 || k == 21 || k == 63) begin
        h.k = k + 1;
        ok = h.randomize();
        `checkd(ok, 1);
        `checkd(sumHolder(h), k + 1);
      end
    end
    h.k = 0;
    ok = h.randomize();
    `checkd(ok, 1);
    `checkd(sumHolder(h), 0);
    h.k = 65;
    ok = h.randomize();
    `checkd(ok, 0);
    o.k = 192;
    ok = o.randomize();
    `checkd(ok, 1);
    `checkd(sumOwn(o, 3), 192);
    o.k = 100;
    ok = o.randomize();
    `checkd(ok, 1);
    `checkd(sumOwn(o, 3), 100);
    o.k = 193;
    ok = o.randomize();
    `checkd(ok, 0);
    b.k = 32;
    ok = b.randomize();
    `checkd(ok, 1);
    `checkd(sumBits(b), 32);
    b.k = 13;
    ok = b.randomize();
    `checkd(ok, 1);
    `checkd(sumBits(b), 13);
    b.k = 33;
    ok = b.randomize();
    `checkd(ok, 0);
    // With the range off, values past it are summed in full
    o.c_range.constraint_mode(0);
    o.k = 500;
    ok = o.randomize() with {
      foreach (v[i]) v[i] inside {[0 : 9]};
    };
    `checkd(ok, 1);
    `checkd(sumOwn(o, 9), 500);
    begin
      automatic Many m = new;
      automatic int unsigned ones = 0;
      ok = m.randomize();
      `checkd(ok, 1);
      foreach (m.fa[i]) begin
        `checkd(m.fa[i] | m.fb[i] | m.fc[i] | m.fd[i] | m.fe[i], 0);
        ones += m.ff[i];
      end
      `checkd(ones, m.nf);
      `checkd(m.nf inside {[1 : 3]}, 1);
    end
    begin
      automatic WithWide m = new;
      automatic int s;
      foreach (m.a[k]) begin
        if (k == 0 || k == 27 || k == 30) begin
          m.k = 64 * (k + 1);
          ok = m.randomize();
          `checkd(ok, 1);
          s = 0;
          foreach (m.a[i]) begin
            `checkd(m.a[i] inside {[1 : 31]}, 1);
            s += int'(m.a[i]);
          end
          `checkd(s, m.k);
        end
      end
      m.k = 64 * 31 + 1;
      ok = m.randomize();
      `checkd(ok, 0);
    end
    begin
      automatic WithSigned m = new;
      automatic int ks[4] = '{-4000, -40 * 128, 40 * 127, 1};
      automatic int s;
      foreach (ks[j]) begin
        m.k = ks[j];
        ok = m.randomize();
        `checkd(ok, 1);
        s = 0;
        foreach (m.s[i]) s += int'(m.s[i]);
        `checkd(s, m.k);
      end
      m.k = -40 * 128 - 1;
      ok = m.randomize();
      `checkd(ok, 0);
    end
    begin
      automatic WithWrap m = new;
      automatic bit [8:0] s = 0;
      ok = m.randomize();
      `checkd(ok, 1);
      foreach (m.w[i]) begin
        `checkd(m.w[i] >= 8'd200, 1);
        s += 9'(m.w[i]);
      end
      `checkd(s, 9'd5);
    end
    begin
      automatic WithCount m = new;
      automatic int s = 0;
      m.k = 20;
      ok = m.randomize();
      `checkd(ok, 1);
      foreach (m.c[i]) s += int'(m.c[i] > 4'd7);
      `checkd(s, 20);
      m.k = 51;
      ok = m.randomize();
      `checkd(ok, 0);
    end
    begin
      automatic WithDyn m = new;
      automatic int s;
      // Of no elements, one, and many
      m.d = new[0];
      m.k = 0;
      ok = m.randomize();
      `checkd(ok, 1);
      m.k = 1;
      ok = m.randomize();
      `checkd(ok, 0);
      m.d = new[1];
      m.k = 63;
      ok = m.randomize();
      `checkd(ok, 1);
      `checkd(m.d[0], 63);
      m.k = 64;
      ok = m.randomize();
      `checkd(ok, 0);
      m.d = new[33];
      m.k = 1000;
      ok = m.randomize();
      `checkd(ok, 1);
      s = 0;
      foreach (m.d[i]) s += int'(m.d[i]);
      `checkd(s, 1000);
    end
    $info("PASSED");
    $finish;
  end
endmodule
