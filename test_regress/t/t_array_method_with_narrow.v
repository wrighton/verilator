// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Array methods and 'with' clauses of 16-bit elements wrap at 16 bits, also where products
// of 16'hffff and 16'hffff do not fit a C int
module t;
  bit [15:0] big;
  bit [15:0] lim;

  initial begin
    big = 16'hfffe;
    big = big + 16'h1;  // 16'hffff, made at run time
    lim = 16'h0007;
    begin
      bit [15:0] q[$];
      bit [7:0] q8[$];
      int q32[$];
      int qi[$];
      q8 = '{8'h01, 8'h02};
      q32 = '{1, 2};
      q.push_back(big);
      q.push_back(16'h0002);
      `checkh(q.sum() with (item * item), 16'h0005);
      `checkh(q.product() with (item * item), 16'h0004);
      `checkh(q.sum() with ((item > lim ? item : 16'h3) * (item > lim ? item : 16'h3)), 16'h000a);
      // An inner clause's argument of the same name does not change the outer one's
      `checkh(q.sum() with (16'(q8.sum() with (item)) + item * item), 16'h000b);
      `checkh(q.sum() with (16'(q32.sum() with (item)) + item * item), 16'h000b);
      qi = q.find_first_index with (item * item == 16'h0001);
      `checkh(qi.size(), 1);
      `checkh(qi[0], 0);
      q.push_back(big);
      `checkh(q.product(), 16'h0002);
      `checkh(q.product() with (item), 16'h0002);
    end
    begin
      bit [15:0] f[3];
      f = '{big, big, 16'h0005};
      `checkh(f.product() with (item), 16'h0005);
      `checkh(f.sum() with (item * item), 16'h001b);
    end
    begin
      // A clause's index read from inside a nested clause
      bit [15:0] ak[bit [15:0]];
      bit [15:0] qq[$];
      ak[big] = 16'h0001;
      qq = '{16'h0001};
      `checkh(ak.sum(x) with (qq.sum(y) with (x.index * x.index)), 16'h0001);
    end
    begin
      int ai[bit [15:0]];
      ai[big] = 1;
      ai[16'h0003] = 2;
      `checkh(ai.sum() with (item.index * item.index), 16'h000a);
    end
    begin
      bit [15:0] a[bit [15:0]];
      a[16'h0001] = big;
      a[16'h0002] = big;
      `checkh(a.product(), 16'h0001);
      `checkh(a.product() with (item), 16'h0001);
      a[16'h0003] = 16'h0007;
      `checkh(a.sum() with ((item > lim ? item : item.index) * (item > lim ? item : item.index)),
              16'h000b);
    end
    begin
      bit [15:0] d[];
      d = new[2];
      d[0] = big;
      d[1] = big;
      `checkh(d.product(), 16'h0001);
      `checkh(d.sum() with (item * item), 16'h0002);
    end
    begin
      bit [64:0] w[int unsigned];
      w[1] = 65'(big);
      w[2] = 65'(big);
      `checkh(w.product() with (16'(item)), 16'h0001);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
