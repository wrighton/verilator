// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Reduction methods on elements and 'with' results wider than 64 bits
module t;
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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
