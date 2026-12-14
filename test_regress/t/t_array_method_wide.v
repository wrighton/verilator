// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv) do begin string gotv_s, expv_s; gotv_s = $sformatf("%p", gotv); expv_s = $sformatf("%p", expv); if (gotv_s != expv_s) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, gotv_s, expv_s); `stop; end end while(0);
// verilog_format: on

// Reduction methods on elements and 'with' results wider than 64 bits
module t;
  import "DPI-C" function chandle dpii_nonnull();
  class Key;
    int id;
  endclass
  typedef enum bit [2:0] {
    E0,
    E1,
    E2,
    E3,
    E4,
    E5,
    E6,
    E7
  } e_t;
  typedef struct packed {
    bit [40:0] hi;
    bit [39:0] lo;
  } sp_t;
  typedef bit signed [99:0] s100_t;

  // 'with' methods on associative arrays of elements wider than 64 bits, checked against loops
  class Assoc #(
      type T = bit [64:0],
      type K = int
  );
    localparam int W = $bits(T);
    static function void check(K keys[$]);
      T a[K];
      T e[K];
      T q[$];
      K kq[$];
      T vq[$];
      K ki[$];
      T exp[$];
      K expk[$];
      T acc;
      T mask;
      bit seen[T];
      bit gotv[T];
      bit gotk[T];
      int nv[T];
      int nk[K];
      int m;
      foreach (keys[i]) begin
        a[keys[i]] = T'({$urandom, $urandom, $urandom, $urandom, $urandom, $urandom});
      end
      a[keys[5]] = a[keys[1]];
      a[keys[7]] = a[keys[2]];
      foreach (a[k]) begin
        q.push_back(a[k]);
        kq.push_back(k);
      end
      mask = T'({$urandom, $urandom, $urandom, $urandom, $urandom, $urandom});

      acc = 0;
      foreach (q[i]) acc += q[i] + 1;
      `checkh(a.sum() with (item + 1), acc);
      acc = 1;
      foreach (q[i]) acc *= q[i] | 1;
      `checkh(a.product() with (item | 1), acc);
      acc = '1;
      foreach (q[i]) acc &= q[i] | mask;
      `checkh(a.and() with (item | mask), acc);
      acc = 0;
      foreach (q[i]) acc |= q[i] << 1;
      `checkh(a.or() with (item << 1), acc);
      acc = 0;
      foreach (q[i]) acc ^= q[i] ^ mask;
      `checkh(a.xor() with (item ^ mask), acc);
      `checkh(e.sum() with (item + 1), 0);
      `checkh(e.product() with (item + 1), 0);
      `checkh(e.and() with (item + 1), 0);
      `checkh(e.or() with (item + 1), 0);
      `checkh(e.xor() with (item + 1), 0);

      m = 0;
      foreach (q[i]) if ((q[i] ^ mask) < (q[m] ^ mask)) m = i;
      vq = a.min() with (item ^ mask);
      `checkh(vq.size(), 1);
      `checkh(vq[0], q[m]);
      m = 0;
      foreach (q[i]) if ((q[i] ^ mask) > (q[m] ^ mask)) m = i;
      vq = a.max() with (item ^ mask);
      `checkh(vq.size(), 1);
      `checkh(vq[0], q[m]);

      // One element or index, in any order, for each value of the expression
      foreach (q[i]) begin
        acc = q[i] >> (W - 2);
        seen[acc] = 1;
      end
      vq = a.unique() with (item >> (W - 2));
      ki = a.unique_index with (item >> (W - 2));
      `checkh(vq.size(), seen.size());
      `checkh(ki.size(), seen.size());
      foreach (vq[i]) begin
        `checkh(vq[i] inside {q}, 1'b1);
        acc = vq[i] >> (W - 2);
        gotv[acc] = 1;
      end
      foreach (ki[i]) begin
        `checkh(a.exists(ki[i]), 1);
        acc = a[ki[i]] >> (W - 2);
        gotk[acc] = 1;
      end
      `checkh(gotv.size(), seen.size());
      `checkh(gotk.size(), seen.size());

      foreach (q[i]) begin
        if (q[i] >= q[3]) begin
          exp.push_back(q[i]);
          expk.push_back(kq[i]);
        end
      end
      vq = a.find_first() with (item >= q[3]);
      ki = a.find_first_index() with (item >= q[3]);
      `checkp(vq, exp[0:0]);
      `checkp(ki, expk[0:0]);
      vq = a.find_last() with (item >= q[3]);
      ki = a.find_last_index() with (item >= q[3]);
      `checkp(vq, exp[$:$]);
      `checkp(ki, expk[$:$]);
      // In any order
      vq = a.find() with (item >= q[3]);
      ki = a.find_index() with (item >= q[3]);
      `checkh(vq.size(), exp.size());
      `checkh(ki.size(), expk.size());
      foreach (exp[i]) begin
        nv[exp[i]] += 1;
        nk[expk[i]] += 1;
      end
      foreach (vq[i]) nv[vq[i]] -= 1;
      foreach (ki[i]) nk[ki[i]] -= 1;
      foreach (nv[v]) `checkh(nv[v], 0);
      foreach (nk[k]) `checkh(nk[k], 0);
      ki = a.find_index() with (item.index == kq[6] || item.index == kq[1]);
      `checkh(ki.size(), 2);
      `checkh(ki[0] == kq[1] && ki[1] == kq[6] || ki[0] == kq[6] && ki[1] == kq[1], 1'b1);

      vq = e.min() with (item ^ mask);
      `checkh(vq.size(), 0);
      vq = e.max() with (item ^ mask);
      `checkh(vq.size(), 0);
      vq = e.unique() with (item >> (W - 2));
      `checkh(vq.size(), 0);
      vq = e.find() with (item >= q[3]);
      `checkh(vq.size(), 0);
      vq = e.find_first() with (item >= q[3]);
      `checkh(vq.size(), 0);
      ki = e.find_last_index() with (item >= q[3]);
      `checkh(ki.size(), 0);
      ki = e.unique_index with (item);
      `checkh(ki.size(), 0);
      ki = e.find_index() with (item >= q[3]);
      `checkh(ki.size(), 0);
      ki = e.find_first_index() with (item >= q[3]);
      `checkh(ki.size(), 0);
      vq = e.find_last() with (item >= q[3]);
      `checkh(vq.size(), 0);
    endfunction
  endclass

  localparam bit [64:0] SUM = 65'h0_0000_0000_0000_0003;
  localparam bit [64:0] PRODUCT = 65'h1_ffff_ffff_ffff_fffd;
  localparam bit [64:0] AND = 65'h0_0000_0000_0000_0001;
  localparam bit [64:0] OR = 65'h1_ffff_ffff_ffff_ffff;
  localparam bit [64:0] XOR = 65'h1_ffff_ffff_ffff_fffd;

  function automatic bit [69:0] flip0(bit [69:0] x);
    return x ^ 70'h1;
  endfunction

  initial begin
    begin
      bit [64:0] f[3];
      bit [64:0] d[];
      bit [64:0] q[$];
      bit [64:0] a[int];
      f = '{65'h0_ffff_ffff_ffff_ffff, 65'h0_0000_0000_0000_0003, 65'h1_0000_0000_0000_0001};
      d = f;
      q = f;
      a = '{1: f[0], 2: f[1], 3: f[2]};

      `checkh(d.sum(), SUM);
      `checkh(d.product(), PRODUCT);
      `checkh(d.and(), AND);
      `checkh(d.or(), OR);
      `checkh(d.xor(), XOR);
      `checkh(q.sum(), SUM);
      `checkh(q.product(), PRODUCT);
      `checkh(q.and(), AND);
      `checkh(q.or(), OR);
      `checkh(q.xor(), XOR);

      `checkh(d.sum() with (item), SUM);
      `checkh(d.product() with (item), PRODUCT);
      `checkh(d.and() with (item), AND);
      `checkh(d.or() with (item), OR);
      `checkh(d.xor() with (item), XOR);
      `checkh(f.sum() with (item), SUM);
      `checkh(f.product() with (item), PRODUCT);
      `checkh(f.and() with (item), AND);
      `checkh(f.or() with (item), OR);
      `checkh(f.xor() with (item), XOR);

      // Fixed-size, dynamic and associative arrays agree
      `checkh(d.sum(), f.sum());
      `checkh(d.product(), f.product());
      `checkh(d.and(), f.and());
      `checkh(d.or(), f.or());
      `checkh(d.xor(), f.xor());
      `checkh(a.sum(), f.sum());
      `checkh(a.product(), f.product());
      `checkh(a.and(), f.and());
      `checkh(a.or(), f.or());
      `checkh(a.xor(), f.xor());
    end
    begin
      // Of runtime values, also on a nonzero descending range, as computed element by
      // element. The values are multiples of 4, so their or() and and() are too
      bit [64:0] f[3];
      bit [64:0] fr[5:3];
      bit [64:0] d[];
      bit [64:0] q[$];
      bit [64:0] v;
      bit [64:0] es;
      bit [64:0] ep;
      bit [64:0] ea;
      bit [64:0] eo;
      bit [64:0] ex;
      v = 65'h1_2345_6789_abcd_ef01;
      for (int r = 0; r < 4; ++r) begin
        v = {v[63:0], v[64] ^ v[62] ^ v[3]};
        f = '{v & ~65'h3, (v ^ 65'h1_0f0f_0f0f_0f0f_0f0f) & ~65'h3, {v[31:0], v[64:32]} & ~65'h3};
        d = f;
        q = f;
        fr = f;
        es = 0;
        ep = 1;
        ea = '1;
        eo = 0;
        ex = 0;
        foreach (f[i]) begin
          es += f[i];
          ep *= f[i];
          ea &= f[i];
          eo |= f[i];
          ex ^= f[i];
        end
        `checkh(eo[1:0], 2'b0);
        `checkh(d.sum(), es);
        `checkh(d.product(), ep);
        `checkh(d.and(), ea);
        `checkh(d.or(), eo);
        `checkh(d.xor(), ex);
        `checkh(q.sum() with (item), es);
        `checkh(q.product() with (item), ep);
        `checkh(q.and() with (item), ea);
        `checkh(q.or() with (item), eo);
        `checkh(q.xor() with (item), ex);
        `checkh(f.sum() with (item), es);
        `checkh(f.product() with (item), ep);
        `checkh(f.and() with (item), ea);
        `checkh(f.or() with (item), eo);
        `checkh(f.xor() with (item), ex);
        `checkh(fr.sum() with (item), es);
        `checkh(fr.product() with (item), ep);
        `checkh(fr.and() with (item), ea);
        `checkh(fr.or() with (item), eo);
        `checkh(fr.xor() with (item), ex);
        `checkh(fr.sum(), es);
        `checkh(fr.or(), eo);
      end
      `checkh(fr.sum() with (65'(item.index)), 65'd12);
    end
    begin
      int n[];
      int na[int];
      n = '{1, 2, 3};
      na = '{1: 1, 2: 2, 3: 3};
      `checkh(n.sum() with (65'(item) << 63), 65'h1_0000_0000_0000_0000);
      `checkh(na.sum() with (65'(item) << 63), 65'h1_0000_0000_0000_0000);
      `checkh(na.product() with (65'(item) << 1), 65'h30);
      `checkh(na.and() with (65'(item) | 65'h1_0000_0000_0000_0000), 65'h1_0000_0000_0000_0000);
      `checkh(na.or() with (65'(item) << 63), 65'h1_8000_0000_0000_0000);
      `checkh(na.xor() with (65'(item) << 63), 65'h0);
    end
    begin
      // 'with' expressions computed on the elements
      bit [69:0] f[3];
      bit [69:0] d[];
      bit [69:0] q[$];
      f = '{70'h3f_ffff_ffff_ffff_fffe, 70'h1, 70'h20_0000_0000_0000_0002};
      d = f;
      q = f;
      `checkh(d.sum() with (item + 1), 70'h20_0000_0000_0000_0004);
      `checkh(q.sum() with (item + 1), 70'h20_0000_0000_0000_0004);
      `checkh(f.sum() with (item + 1), 70'h20_0000_0000_0000_0004);
      `checkh(d.product() with (item + 1), 70'h3f_ffff_ffff_ffff_fffa);
      `checkh(q.and() with (item | 1), 70'h1);
      `checkh(d.and() with (item | 1), 70'h1);
      `checkh(q.or() with (item << 1), 70'h3f_ffff_ffff_ffff_fffe);
      `checkh(f.xor() with (item ^ 70'h1), 70'h1f_ffff_ffff_ffff_fffc);
      `checkh(d.sum() with (int'(item + 1)), 4);
      `checkh(q.sum() with (item.index == 1 ? item + 1 : item), 70'h20_0000_0000_0000_0002);
      begin
        // Signed and unsigned arithmetic on 65-bit elements
        typedef bit signed [64:0] S;
        S sq[$];
        bit [64:0] wq[$];
        sq = '{3, 5};
        `checkh(sq.sum() with (S'(item) * S'(item.index)), 65'sd5);
        wq = '{65'h1_0000_0000_0000_0000, 65'h1};
        `checkh(wq.sum() with (item + 1), 65'h1_0000_0000_0000_0003);
      end
    end
    begin
      // 'with' expressions on wide elements and indexes of all methods, each copying the
      // element where it is used
      bit [69:0] base;
      bit [69:0] q[$];
      bit [69:0] d[];
      bit [69:0] fd[3:1];
      bit [69:0] qv[$];
      int qi[$];
      int ai[bit [69:0]];
      base = 70'h20_0000_0000_0000_0000;
      q = '{base | 70'h1, 70'h2, 70'h3};
      fd = q;
      `checkh(q.sum() with (item.index == 1 ? 70'h5 : item), base | 70'h9);
      `checkh(fd.sum() with (item.index == 2 ? 70'h5 : item), base | 70'h9);
      `checkh(q.sum() with (flip0(item)), base | 70'h5);
      d = q;
      d.sort with (item + base);
      `checkh(d[0], base | 70'h1);
      `checkh(d[1], 70'h2);
      `checkh(d[2], 70'h3);
      d.rsort with (flip0(item) ^ base);
      `checkh(d[0], 70'h2);
      `checkh(d[2], base | 70'h1);
      qv = q.find with (item + 1 == 70'h3);
      `checkh(qv.size(), 1);
      `checkh(qv[0], 70'h2);
      qi = q.find_first_index with (item + 1 > 70'h3);
      `checkh(qi.size(), 1);
      `checkh(qi[0], 0);
      qv = q.min with (item + 1);
      `checkh(qv[0], 70'h2);
      qv = q.max with (item + 1);
      `checkh(qv[0], base | 70'h1);
      qv = q.unique with ((item + 1) & 70'h2);
      `checkh(qv.size(), 2);
      ai[base|70'h1] = 3;
      ai[70'h2] = 4;
      `checkh(ai.sum() with (70'(item.index) + 70'(1)), base | 70'h5);
      qi = ai.find with (70'(item.index) + 70'(1) > 70'h10);
      `checkh(qi.size(), 1);
      `checkh(qi[0], 3);
    end
    begin
      bit [64:0] e[];
      int ea[int];
      `checkh(e.sum(), 65'h0);
      `checkh(e.product(), 65'h0);
      `checkh(e.and(), 65'h0);
      `checkh(e.product() with (item), 65'h0);
      `checkh(e.and() with (item), 65'h0);
      `checkh(ea.product() with (65'(item)), 65'h0);
      `checkh(ea.and() with (65'(item)), 65'h0);
    end
    begin
      // A wide key reading item.index, which copies the element in a conditional
      bit [69:0] fi[4];
      bit [69:0] top;
      top = 70'h1 << 68;
      fi = '{70'h1, 70'h2, 70'h3, 70'h4};
      fi.rsort with (item.index[0] ? top | item : item);
      `checkh(fi[0], 70'h4);
      `checkh(fi[1], 70'h2);
      `checkh(fi[2], 70'h3);
      `checkh(fi[3], 70'h1);
      fi = '{70'h1, 70'h2, 70'h3, 70'h4};
      fi.sort with (item.index[0] ? top | item : item);
      `checkh(fi[0], 70'h1);
      `checkh(fi[1], 70'h3);
      `checkh(fi[2], 70'h2);
      `checkh(fi[3], 70'h4);
    end
    begin
      // A wide unary 'with' expression of min and max
      bit signed [94:0] sq[$];
      bit [94:0] uq[$];
      bit signed [94:0] sv[$];
      bit [94:0] uv[$];
      bit [94:0] three;
      three = 95'd3;
      sq = '{95'sd5, -95'(three), 95'sd1};
      uq = '{95'd5, three, 95'd1};
      sv = sq.max with (-item);
      `checkh(sv.size(), 1);
      `checkh(sv[0], -95'sd3);
      sv = sq.min with (-item);
      `checkh(sv[0], 95'sd5);
      uv = uq.max with (-item);
      `checkh(uv.size(), 1);
      `checkh(uv[0], 95'd1);
      uv = uq.min with (-item);
      `checkh(uv[0], 95'd5);
    end
    begin
      // A descending range sorts by a wide key as by a narrow key
      bit [69:0] wide_desc[5:3];
      bit [15:0] narrow_desc[5:3];
      bit ascending;
      bit descending;
      wide_desc = '{70'd3, 70'd1, 70'd2};
      narrow_desc = '{16'd3, 16'd1, 16'd2};
      wide_desc.sort with (item + 70'd1);
      narrow_desc.sort with (item + 16'd1);
      for (int j = 3; j <= 5; ++j) `checkh(wide_desc[j], 70'(narrow_desc[j]));
      // The elements read in index order are sorted (direction not checked), and are the
      // elements before the sort
      ascending = wide_desc[3] <= wide_desc[4] && wide_desc[4] <= wide_desc[5];
      descending = wide_desc[3] >= wide_desc[4] && wide_desc[4] >= wide_desc[5];
      `checkh(ascending || descending, 1'b1);
      `checkh(70'd1 inside {wide_desc} && 70'd2 inside {wide_desc} && 70'd3 inside {wide_desc},
              1'b1);
    end
    begin
      // A nested clause reads an outer clause's argument at the outer element's width
      bit [63:0] outer_q[$];
      bit [31:0] inner_q[$];
      bit [63:0] got[$];
      bit [95:0] wide_outer_q[$];
      bit [69:0] wide_inner_q[$];
      bit [95:0] wide_got[$];
      outer_q = '{64'h1_0000_0000, 64'h0};
      inner_q = '{32'd7};
      got = outer_q.find(outer_value)
          with (inner_q.find(inner_value) with (outer_value != 64'd0).size() != 0);
      `checkh(got.size(), 1);
      `checkh(got[0], 64'h1_0000_0000);
      `checkh(outer_q.sum(x) with (64'(inner_q.sum(y) with (32'(x >> 32) + y))), 64'hf);
      wide_outer_q = '{96'h1_0000_0000_0000_0000_0000, 96'h0};
      wide_inner_q = '{70'd7};
      wide_got = wide_outer_q.find(outer_value)
          with (wide_inner_q.find(inner_value) with (outer_value != 96'd0).size() != 0);
      `checkh(wide_got.size(), 1);
      `checkh(wide_got[0], 96'h1_0000_0000_0000_0000_0000);
      `checkh(wide_outer_q.sum(x) with (96'(wide_inner_q.sum(y) with (70'(x >> 80) + y))), 96'hf);
    end
    begin
      int unsigned ik[$];
      string sk[$];
      bit [69:0] wk[$];
      Key ck[$];
      e_t ek[$];
      Key k;
      for (int i = 0; i < 8; ++i) begin
        ik.push_back(i * 7 + int'($urandom_range(3)));
        sk.push_back($sformatf("k%0d", 9 - i));
        wk.push_back({6'(7 - i), $urandom, $urandom});
        k = new;
        k.id = i;
        ck.push_back(k);
        ek.push_back(e_t'(7 - i));
      end
      Assoc#(bit [64:0], int unsigned)::check(ik);
      Assoc#(bit [64:0], string)::check(sk);
      Assoc#(bit [64:0], bit [69:0])::check(wk);
      Assoc#(bit signed [64:0], int unsigned)::check(ik);
      Assoc#(bit signed [64:0], string)::check(sk);
      Assoc#(bit signed [64:0], bit [69:0])::check(wk);
      Assoc#(bit [95:0], int unsigned)::check(ik);
      Assoc#(bit [95:0], string)::check(sk);
      Assoc#(bit [95:0], bit [69:0])::check(wk);
      Assoc#(bit signed [95:0], int unsigned)::check(ik);
      Assoc#(bit signed [95:0], string)::check(sk);
      Assoc#(bit signed [95:0], bit [69:0])::check(wk);
      Assoc#(bit [127:0], int unsigned)::check(ik);
      Assoc#(bit [127:0], string)::check(sk);
      Assoc#(bit [127:0], bit [69:0])::check(wk);
      Assoc#(bit signed [127:0], int unsigned)::check(ik);
      Assoc#(bit signed [127:0], string)::check(sk);
      Assoc#(bit signed [127:0], bit [69:0])::check(wk);
      Assoc#(bit [160:0], int unsigned)::check(ik);
      Assoc#(bit [160:0], string)::check(sk);
      Assoc#(bit [160:0], bit [69:0])::check(wk);
      Assoc#(bit signed [160:0], int unsigned)::check(ik);
      Assoc#(bit signed [160:0], string)::check(sk);
      Assoc#(bit signed [160:0], bit [69:0])::check(wk);
      Assoc#(logic [70:0], int unsigned)::check(ik);
      Assoc#(logic signed [70:0], int unsigned)::check(ik);
      Assoc#(sp_t, int unsigned)::check(ik);
      Assoc#(s100_t, int unsigned)::check(ik);
      Assoc#(bit [0:72], int unsigned)::check(ik);
      Assoc#(bit [64:0], Key)::check(ck);
      Assoc#(bit signed [95:0], Key)::check(ck);
      Assoc#(bit [64:0], e_t)::check(ek);
      Assoc#(bit signed [95:0], e_t)::check(ek);
    end
    begin
      // A locator method's 'with' expression is true when any of its bits is set
      // (IEEE 1800-2023 7.12.1)
      bit [69:0] hi;
      bit [69:0] wa[int unsigned];
      bit [31:0] na[int unsigned];
      bit [69:0] wv[$];
      bit [31:0] nv[$];
      int unsigned ki[$];
      hi = 70'h1 << $urandom_range(69, 64);
      wa = '{1: 70'h0, 2: hi, 5: 70'h0, 7: 70'h1};
      na = '{1: 32'h0, 2: 32'(hi >> 38), 5: 32'h0, 7: 32'h1};
      wv = wa.find() with (item);
      `checkh(wv.size(), 2);
      wv.sort();
      `checkh(wv[0], 70'h1);
      `checkh(wv[1], hi);
      wv = wa.find_first() with (item);
      `checkh(wv.size(), 1);
      `checkh(wv[0], hi);
      wv = wa.find_last() with (item);
      `checkh(wv.size(), 1);
      `checkh(wv[0], 70'h1);
      ki = wa.find_index() with (item);
      `checkh(ki.size(), 2);
      ki.sort();
      `checkh(ki[0], 2);
      `checkh(ki[1], 7);
      ki = wa.find_first_index() with (item);
      `checkh(ki.size(), 1);
      `checkh(ki[0], 2);
      ki = wa.find_last_index() with (item);
      `checkh(ki.size(), 1);
      `checkh(ki[0], 7);
      nv = na.find() with (item);
      `checkh(nv.size(), 2);
      nv.sort();
      `checkh(nv[0], 32'h1);
      `checkh(nv[1], 32'(hi >> 38));
      nv = na.find_first() with (item);
      `checkh(nv.size(), 1);
      `checkh(nv[0], 32'(hi >> 38));
      nv = na.find_last() with (item);
      `checkh(nv.size(), 1);
      `checkh(nv[0], 32'h1);
      ki = na.find_index() with (item);
      `checkh(ki.size(), 2);
      ki.sort();
      `checkh(ki[0], 2);
      `checkh(ki[1], 7);
      ki = na.find_first_index() with (item);
      `checkh(ki.size(), 1);
      `checkh(ki[0], 2);
      ki = na.find_last_index() with (item);
      `checkh(ki.size(), 1);
      `checkh(ki[0], 7);
      nv = na.find() with (real'(item) * 0.5);
      `checkh(nv.size(), 2);
      nv.sort();
      `checkh(nv[0], 32'h1);
      `checkh(nv[1], 32'(hi >> 38));
      begin
        bit [69:0] wq[$];
        bit [69:0] wd[];
        bit [69:0] wf[4];
        bit [69:0] ww[string];
        int ii[$];
        wq = '{70'h0, hi, 70'h0, 70'h1};
        wd = wq;
        wf = '{70'h0, hi, 70'h0, 70'h1};
        ww = '{"a": 70'h0, "b": hi, "c": 70'h0, "d": 70'h1};
        wv = wq.find() with (item);
        `checkh(wv.size(), 2);
        wv.sort();
        `checkh(wv[0], 70'h1);
        `checkh(wv[1], hi);
        ii = wd.find_last_index() with (item);
        `checkh(ii.size(), 1);
        `checkh(ii[0], 3);
        wv = wf.find_first() with (item);
        `checkh(wv.size(), 1);
        `checkh(wv[0], hi);
        wv = ww.find() with (item);
        `checkh(wv.size(), 2);
        wv.sort();
        `checkh(wv[0], 70'h1);
        `checkh(wv[1], hi);
      end
      begin
        // Real and chandle expressions, true when nonzero or not null
        chandle nch;
        chandle ch;
        ch = dpii_nonnull();
        wv = wa.find() with (real'(item[1:0]) - 1.0);
        `checkh(wv.size(), 3);
        wv.sort();
        `checkh(wv[0], 70'h0);
        `checkh(wv[1], 70'h0);
        `checkh(wv[2], hi);
        wv = wa.find_first() with (real'(item[1:0]) - 1.0);
        `checkh(wv.size(), 1);
        `checkh(wv[0], 70'h0);
        wv = wa.find_last() with (real'(item[1:0]) - 1.0);
        `checkh(wv.size(), 1);
        `checkh(wv[0], 70'h0);
        ki = wa.find_index() with (real'(item[1:0]) - 1.0);
        `checkh(ki.size(), 3);
        ki.sort();
        `checkh(ki[0], 1);
        `checkh(ki[1], 2);
        `checkh(ki[2], 5);
        ki = wa.find_first_index() with (real'(item[1:0]) - 1.0);
        `checkh(ki[0], 1);
        ki = wa.find_last_index() with (real'(item[1:0]) - 1.0);
        `checkh(ki[0], 5);
        wv = wa.find() with (ch);
        `checkh(wv.size(), 4);
        wv.sort();
        `checkh(wv[0], 70'h0);
        `checkh(wv[1], 70'h0);
        `checkh(wv[2], 70'h1);
        `checkh(wv[3], hi);
        wv = wa.find_first() with (nch);
        `checkh(wv.size(), 0);
        wv = wa.find_last() with (ch);
        `checkh(wv[0], 70'h1);
        ki = wa.find_index() with (nch);
        `checkh(ki.size(), 0);
        ki = wa.find_first_index() with (ch);
        `checkh(ki[0], 1);
        ki = wa.find_last_index() with (ch);
        `checkh(ki[0], 7);
      end
      begin
        // Class handle expressions, true when not null
        Key h;
        Key n;
        int iq[$];
        int id[];
        int ifx[3];
        int ia[int];
        int iw[string];
        int ir[$];
        h = new;
        iq = '{1, 2, 3};
        id = iq;
        ifx = '{1, 2, 3};
        ia = '{-1: 1, 2: 2};
        iw = '{"a": 1, "b": 2};
        ir = iq.find() with (item == 2 ? h : n);
        `checkh(ir.size(), 1);
        `checkh(ir[0], 2);
        ir = id.find_index() with (item == 3 ? h : n);
        `checkh(ir.size(), 1);
        `checkh(ir[0], 2);
        ir = ifx.find_first() with (n);
        `checkh(ir.size(), 0);
        ir = ifx.find_last() with (h);
        `checkh(ir[0], 3);
        ir = ia.find_first_index() with (item == 2 ? h : n);
        `checkh(ir.size(), 1);
        `checkh(ir[0], 2);
        ir = iw.find() with (item == 1 ? h : n);
        `checkh(ir.size(), 1);
        `checkh(ir[0], 1);
        wv = wa.find() with (item == hi ? h : n);
        `checkh(wv.size(), 1);
        `checkh(wv[0], hi);
        ki = wa.find_last_index() with (h);
        `checkh(ki[0], 7);
      end
      begin
        // A null expression, never true
        int iq[$];
        int ir[$];
        iq = '{1, 2};
        ir = iq.find() with (null);
        `checkh(ir.size(), 0);
        ir = iq.find_index() with (null);
        `checkh(ir.size(), 0);
        wv = wa.find() with (null);
        `checkh(wv.size(), 0);
        ki = wa.find_last_index() with (null);
        `checkh(ki.size(), 0);
      end
    end
    begin
      // Signed wide elements without a clause, ordered by value, also with a signed index
      bit signed [99:0] sa[int];
      bit signed [99:0] su[int unsigned];
      bit signed [99:0] sv[$];
      sa = '{-1: -100'sd5, 1: 100'sd7, 3: 100'sd2};
      su = '{1: -100'sd5, 2: 100'sd7, 3: 100'sd2};
      sv = sa.min();
      `checkh(sv.size(), 1);
      `checkh(sv[0], -100'sd5);
      sv = sa.max();
      `checkh(sv.size(), 1);
      `checkh(sv[0], 100'sd7);
      sv = su.min();
      `checkh(sv.size(), 1);
      `checkh(sv[0], -100'sd5);
      sv = su.max();
      `checkh(sv.size(), 1);
      `checkh(sv[0], 100'sd7);
    end
    begin
      // Real and string 'with' expressions
      bit [69:0] hi;
      bit [69:0] ra[string];
      bit [69:0] rv[$];
      string rk[$];
      int pq[$];
      hi = 70'h1 << $urandom_range(69, 64);
      ra = '{"a": hi | 70'h1, "b": hi | 70'h2, "c": 70'h3, "d": 70'h7};
      pq = '{1, 2, 3};
      `checkh(ra.product() with (real'(item[1:0]) + 0.5) == 45.9375, 1'b1);
      `checkh(pq.product() with (real'(item) + 0.5) == 13.125, 1'b1);
      `checkh(ra.sum() with (real'(item[1:0]) * 0.25) == 2.25, 1'b1);
      rv = ra.unique() with (real'(item[1:0]));
      `checkh(rv.size(), 3);
      `checkh(rv.sum() with (70'(item[1:0])), 70'h6);
      rv = ra.unique() with ($sformatf("%0d", item[1:0]));
      `checkh(rv.size(), 3);
      `checkh(rv.sum() with (70'(item[1:0])), 70'h6);
      rk = ra.unique_index with ($sformatf("%0d", item[0]));
      `checkh(rk.size(), 2);
      `checkh(ra[rk[0]][0] != ra[rk[1]][0], 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
