// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkq1(gotq,expv) do if (gotq.size() !== 1 || gotq[0] !== (expv)) begin $write("%%Error: %s:%0d:  got size=%0d [0]='h%x exp='h%x\n", `__FILE__,`__LINE__, gotq.size(), gotq[0], (expv)); `stop; end while(0);
// verilog_format: on

class Ord #(
    int W = 8
);
  typedef bit signed [W-1:0] T;
  localparam T MINV = {1'b1, {(W - 1) {1'b0}}};
  localparam T MAXV = ~MINV;
  // 'z' is zero, at run time
  static task check(int z);
    // Test: min and max order signed elements of W bits by value
    T q[$];
    T d[];
    T a[int];
    T v[$];
    q = '{T'(3 + z), MINV, MAXV, T'(-1 - z)};
    d = '{T'(3 + z), MINV, MAXV, T'(-1 - z)};
    a = '{0: T'(3 + z), 1: MINV, 2: MAXV, 3: T'(-1 - z)};
    v = q.min;
    `checkq1(v, MINV);
    v = q.max;
    `checkq1(v, MAXV);
    v = d.min;
    `checkq1(v, MINV);
    v = d.max;
    `checkq1(v, MAXV);
    v = a.min;
    `checkq1(v, MINV);
    v = a.max;
    `checkq1(v, MAXV);
  endtask
endclass

module t;
  typedef bit signed [4:0] s5_t;
  typedef bit signed [69:0] s70_t;
  typedef enum int {
    EN = -2,
    EZ = 0,
    EP = 1
  } e_t;
  int z;

  initial begin
    begin
      // Test: ordering methods of a queue order signed elements by value
      int q[$];
      int qv[$];
      q = '{5, -7, 3, -1};
      q.sort;
      `checkp(q, "'{'hfffffff9, 'hffffffff, 'h3, 'h5}");
      q.rsort;
      `checkp(q, "'{'h5, 'h3, 'hffffffff, 'hfffffff9}");
      qv = q.min;
      `checkp(qv, "'{'hfffffff9}");
      qv = q.max;
      `checkp(qv, "'{'h5}");
      // Test: a signed 'with' key orders by value
      q.sort with (item);
      `checkp(q, "'{'hfffffff9, 'hffffffff, 'h3, 'h5}");
      q.rsort(x) with (x);
      `checkp(q, "'{'h5, 'h3, 'hffffffff, 'hfffffff9}");
      q.sort with (-item);
      `checkp(q, "'{'h5, 'h3, 'hffffffff, 'hfffffff9}");
      qv = q.min with (item + 1);
      `checkp(qv, "'{'hfffffff9}");
      qv = q.max with (-item);
      `checkp(qv, "'{'hfffffff9}");
      // Test: a real 'with' key orders by value
      q.sort with (real'(item) / 2);
      `checkp(q, "'{'hfffffff9, 'hffffffff, 'h3, 'h5}");
      // Test: an unsigned 'with' key of signed elements orders unsigned
      q.sort with (unsigned'(item));
      `checkp(q, "'{'h3, 'h5, 'hfffffff9, 'hffffffff}");
      // Test: min and max of an empty queue are empty
      q = {};
      qv = q.min;
      `checkh(qv.size(), 0);
      qv = q.max;
      `checkh(qv.size(), 0);
    end
    begin
      // Test: unsigned elements order unsigned
      int unsigned q[$];
      int unsigned qv[$];
      q = '{32'h7fffffff, 32'hffffffff, 32'h80000000};
      qv = q.min;
      `checkq1(qv, 32'h7fffffff);
      qv = q.max;
      `checkq1(qv, 32'hffffffff);
    end
    begin
      // Test: dynamic and fixed-size arrays, narrow and wide elements
      byte d[];
      byte dv[$];
      s5_t u[4];
      s5_t uv[$];
      longint l[3];
      longint lv[$];
      s70_t w[$];
      s70_t wv[$];
      e_t e[$];
      int bq[$:3];
      int bqv[$];
      d = '{8'sd100, -8'sd100, 8'sd0};
      d.sort;
      `checkp(d, "'{'h9c, 'h0, 'h64}");
      dv = d.max;
      `checkp(dv, "'{'h64}");
      u = '{5'sd3, -5'sd16, 5'sd15, -5'sd1};
      u.sort;
      `checkp(u, "'{'h10, 'h1f, 'h3, 'hf}");
      u.rsort;
      `checkp(u, "'{'hf, 'h3, 'h1f, 'h10}");
      uv = u.min;
      `checkp(uv, "'{'h10}");
      l = '{64'sd1 <<< 40, -64'sd1 <<< 40, 64'sd7};
      lv = l.min;
      `checkp(lv, "'{'hffffff0000000000}");
      lv = l.max with (item);
      `checkp(lv, "'{'h10000000000}");
      w = '{70'sd5, -70'sd5, 70'sd1 <<< 68};
      w.sort;
      `checkp(w, "'{'h3ffffffffffffffffb, 'h5, 'h100000000000000000}");
      wv = w.min;
      `checkp(wv, "'{'h3ffffffffffffffffb}");
      e = '{EP, EN, EZ};
      e.sort;
      `checkh(e.size(), 3);
      `checkh(e[0] === EN, 1'b1);
      `checkh(e[1] === EZ, 1'b1);
      `checkh(e[2] === EP, 1'b1);
      // Test: a bounded queue
      bqv = bq.min;
      `checkh(bqv.size(), 0);
      bqv = bq.max;
      `checkh(bqv.size(), 0);
      bq = '{4, -6, 2};
      bqv = bq.min;
      `checkq1(bqv, -6);
      bqv = bq.max;
      `checkq1(bqv, 4);
    end
    begin
      // Test: associative arrays order signed values by value
      int a[string];
      int av[$];
      a = '{"x": 4, "y": -4, "z": 0};
      av = a.min;
      `checkp(av, "'{'hfffffffc}");
      av = a.max;
      `checkp(av, "'{'h4}");
      av = a.min with (-item);
      `checkp(av, "'{'h4}");
      // Test: min and max of an empty associative array are empty
      a.delete();
      av = a.min;
      `checkh(av.size(), 0);
      av = a.max;
      `checkh(av.size(), 0);
    end
    if (!$value$plusargs("z=%d", z)) z = 0;
    Ord#(5)::check(z);
    Ord#(15)::check(z);
    Ord#(16)::check(z);
    Ord#(31)::check(z);
    Ord#(33)::check(z);
    Ord#(63)::check(z);
    Ord#(64)::check(z);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
