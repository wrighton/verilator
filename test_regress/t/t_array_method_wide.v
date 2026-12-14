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
    endfunction
  endclass

  localparam bit [64:0] SUM = 65'h0_0000_0000_0000_0003;
  localparam bit [64:0] PRODUCT = 65'h1_ffff_ffff_ffff_fffd;
  localparam bit [64:0] AND = 65'h0_0000_0000_0000_0001;
  localparam bit [64:0] OR = 65'h1_ffff_ffff_ffff_ffff;
  localparam bit [64:0] XOR = 65'h1_ffff_ffff_ffff_fffd;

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
      int ik[$];
      string sk[$];
      bit [69:0] wk[$];
      bit signed [69:0] swk[$];
      Key ck[$];
      e_t ek[$];
      Key k;
      for (int i = 0; i < 8; ++i) begin
        ik.push_back(i * 7 - 20 + int'($urandom_range(3)));
        sk.push_back($sformatf("k%0d", 9 - i));
        wk.push_back({6'(7 - i), $urandom, $urandom});
        swk.push_back({6'(i - 4), $urandom, $urandom});
        k = new;
        k.id = i;
        ck.push_back(k);
        ek.push_back(e_t'(7 - i));
      end
      Assoc#(bit [64:0], int)::check(ik);
      Assoc#(bit [64:0], string)::check(sk);
      Assoc#(bit [64:0], bit [69:0])::check(wk);
      Assoc#(bit signed [64:0], int)::check(ik);
      Assoc#(bit signed [64:0], string)::check(sk);
      Assoc#(bit signed [64:0], bit [69:0])::check(wk);
      Assoc#(bit [95:0], int)::check(ik);
      Assoc#(bit [95:0], string)::check(sk);
      Assoc#(bit [95:0], bit [69:0])::check(wk);
      Assoc#(bit signed [95:0], int)::check(ik);
      Assoc#(bit signed [95:0], string)::check(sk);
      Assoc#(bit signed [95:0], bit [69:0])::check(wk);
      Assoc#(bit [127:0], int)::check(ik);
      Assoc#(bit [127:0], string)::check(sk);
      Assoc#(bit [127:0], bit [69:0])::check(wk);
      Assoc#(bit signed [127:0], int)::check(ik);
      Assoc#(bit signed [127:0], string)::check(sk);
      Assoc#(bit signed [127:0], bit [69:0])::check(wk);
      Assoc#(bit [160:0], int)::check(ik);
      Assoc#(bit [160:0], string)::check(sk);
      Assoc#(bit [160:0], bit [69:0])::check(wk);
      Assoc#(bit signed [160:0], int)::check(ik);
      Assoc#(bit signed [160:0], string)::check(sk);
      Assoc#(bit signed [160:0], bit [69:0])::check(wk);
      Assoc#(logic [70:0], int)::check(ik);
      Assoc#(logic signed [70:0], int)::check(ik);
      Assoc#(sp_t, int)::check(ik);
      Assoc#(s100_t, int)::check(ik);
      Assoc#(bit [0:72], int)::check(ik);
      Assoc#(bit [64:0], bit signed [69:0])::check(swk);
      Assoc#(bit signed [95:0], bit signed [69:0])::check(swk);
      Assoc#(bit [64:0], Key)::check(ck);
      Assoc#(bit signed [95:0], Key)::check(ck);
      Assoc#(bit [64:0], e_t)::check(ek);
      Assoc#(bit signed [95:0], e_t)::check(ek);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
