// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2019 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Filler #(type T = int);
  static function int fill();
    T q;
    q = '{1, 2, 3, 4, 5, 6, 7, 8};
    return q.size();
  endfunction
endclass

class Base;
endclass

class Derived extends Base;
endclass

package Pkg;
  function automatic int lim(int a);
    return a * 2 + 1;
  endfunction
endpackage

class Cls;
  static function int lim(int a);
    return a + 4;
  endfunction
endclass

module t;

  localparam TWO = 2;

  function automatic int bounded_size(int q[$:1]);
    return q.size();
  endfunction

  function automatic int lim(int a);
    return a - 1;
  endfunction

  int q[$ : TWO];  // Shall not go higher than [2], i.e. size 3

  initial begin
    q.push_front(3);
    if (q.size() != 1) $stop;
    q.push_front(2);
    if (q.size() != 2) $stop;
    q.push_front(1);
    if (q.size() != 3) $stop;
    q.push_front(0);
    if (q.size() != 3) $stop;
    q[3] = -1;
    if (q.size() != 3) $stop;
    if (q[0] != 0) $stop;
    if (q[1] != 1) $stop;
    if (q[2] != 2) $stop;

    q.delete();
    q.push_back(0);
    q.push_back(1);
    q.push_back(2);
    if (q.size() != 3) $stop;
    q.push_back(3);
    if (q.size() != 3) $stop;
    if (q[0] != 0) $stop;
    if (q[1] != 1) $stop;
    if (q[2] != 2) $stop;

    // Test insert on bounded queue
    q.delete();
    q.push_back(10);
    q.push_back(30);
    if (q.size() != 2) $stop;
    q.insert(1, 20);  // insert into middle while capacity remains
    if (q.size() != 3) $stop;
    if (q[0] != 10) $stop;
    if (q[1] != 20) $stop;
    if (q[2] != 30) $stop;
    // Insert on a full bounded queue discards the highest-numbered element (IEEE 1800-2023 7.10.3)
    q.insert(1, 99);
    `checkd(q.size(), 3);
    `checkd(q[0], 10);
    `checkd(q[1], 99);
    `checkd(q[2], 20);

    // Assigning a longer queue discards only the elements beyond the bound
    begin
      int src[$];
      int big[$:3];
      int same[$:TWO];
      src = '{1, 2, 3, 4, 5};
      q = src;
      `checkd(q.size(), 3);
      `checkd(q[0], 1);
      `checkd(q[1], 2);
      `checkd(q[2], 3);
      big = '{6, 7, 8, 9};
      q = big;
      `checkd(q.size(), 3);
      `checkd(q[0], 6);
      `checkd(q[1], 7);
      `checkd(q[2], 8);
      same = '{4, 5, 6};
      q = same;  // Same bound, nothing to discard
      `checkd(q.size(), 3);
      `checkd(q[2], 6);
      // Assignment pattern and unpacked array concatenation (IEEE 1800-2023 10.10)
      q = '{1, 2, 3, 4, 5, 6, 7};
      `checkd(q.size(), 3);
      `checkd(q[2], 3);
      q = {src, 9};
      `checkd(q.size(), 3);
      `checkd(q[2], 3);
      // A keyed assignment pattern sized by its largest index key
      q = '{4: 7, default: 1};
      `checkd(q.size(), 3);
      `checkd(q[2], 1);
    end

    begin
      string s[$:1];
      string src[$];
      src = '{"a", "b", "c"};
      s = src;
      `checkd(s.size(), 2);
      `checks(s[1], "b");
      // A concatenation of several items warns once, with the full attempted size
      s = {"d", "e", "f", "g"};
      `checkd(s.size(), 2);
      `checks(s[1], "e");
    end

    begin  // Bounded queues as elements of a queue of queues (IEEE 1800-2023 7.10)
      typedef int bq1_t[$:1];
      int qb[$:4];
      int src[$];
      int qq[$][$];
      bq1_t qbq[$];
      qb = '{1, 2};
      qq.push_back(qb);
      qq.push_front(qb);
      qq.insert(1, qb);
      `checkd(qq.size(), 3);
      `checkd(qq[2][1], 2);
      src = '{3, 4, 5};
      qbq.push_back(src);  // Discards the element beyond the bound
      `checkd(qbq[0].size(), 2);
      `checkd(qbq[0][1], 4);
    end

    begin  // A bounded queue pushed into a queue of queues keeps its elements' default value
      typedef struct {
        int a = 5;
        int b;
      } s_t;
      s_t sb[$:3];
      s_t sq[$][$];
      s_t e;
      int idx;
      sb.push_back(e);
      sq.push_back(sb);
      idx = sb.size() + 6;
      `checkd(sq[0][idx].a, 5);
    end

    begin  // Comparing and assigning queues of different bounds compares the elements
      int qb[$:1];
      int qu[$];
      qb = '{1, 2};
      qu = '{1, 2, 3};
      `checkd(qb == qu, 1'b0);
      `checkd(qu == qb, 1'b0);
      `checkd(qb != qu, 1'b1);
      `checkd(qu != qb, 1'b1);
      qu = '{1, 2};
      `checkd(qb == qu, 1'b1);
      `checkd(qu == qb, 1'b1);
      `checkd(qb != qu, 1'b0);
      `checkd(qu != qb, 1'b0);
      qu = '{1, 3};
      `checkd(qb == qu, 1'b0);
      `checkd(qu != qb, 1'b1);
      qu = '{7, 8, 9};
      qb = qu;  // Discards the element beyond the bound
      `checkd(qb.size(), 2);
      `checkd(qb[1], 8);
      qu = qb;
      `checkd(qu.size(), 2);
      `checkd(qu == qb, 1'b1);
    end

    begin
      Base bq[$:1];
      Derived dq[$];
      Derived d;
      d = new;
      dq = '{d, d, d};
      // verilator lint_off NONSTD
      bq = dq;
      `checkd(bq.size(), 2);
      bq.delete();
      bq = dq[0:2];  // From a temporary
      // verilator lint_on NONSTD
      `checkd(bq.size(), 2);
    end

    // Type parameters differing only in the queue bound
    begin
      typedef int qa_t[$:TWO + 1];
      typedef int qb_t[$:TWO * 3];
      typedef int qz_t[$:0];
      typedef int qu_t[$];
      int sa, sb, sz, su;
      sa = Filler#(qa_t)::fill();
      sb = Filler#(qb_t)::fill();
      sz = Filler#(qz_t)::fill();
      su = Filler#(qu_t)::fill();
      `checkd(sa, 4);
      `checkd(sb, 7);
      `checkd(sz, 1);
      `checkd(su, 8);
    end

    begin
      typedef int bq1_t[$:1];
      typedef int bq2_t[$:2];
      typedef int bq3_t[$:3];
      bq3_t tq;
      tq = '{1, 2, 3, 4, 5, 6};
      `checkd(tq.size(), 4);
      `checkd(tq[3], 4);
      tq = {5, 6, 7, 8, 9, 10, 11};
      `checkd(tq.size(), 4);
      `checkd(tq[3], 8);
      // A spliced queue with a smaller bound is truncated first
      q = {bq1_t'{1, 2, 3}, 9};
      `checkd(q.size(), 3);
      `checkd(q[1], 2);
      `checkd(q[2], 9);
      // A spliced queue of another type with an equal bound
      q = {bq2_t'{4, 5, 6}, 7};
      `checkd(q.size(), 3);
      `checkd(q[2], 6);
    end

    begin
      // Casts to and from a bounded queue type, and streams into bounded queues
      typedef int bq1_t[$:1];
      typedef int uq_t[$];
      int src[$];
      bq1_t b;
      int u[$];
      src = '{'h01020304, 9, 10};
      b = bq1_t'(src);
      `checkd(b.size(), 2);
      `checkd(b[0], 'h01020304);
      `checkd(b[1], 9);
      `checkd($size(bq1_t'(src)), 2);
      u = uq_t'(b);
      `checkd(u.size(), 2);
      `checkd(u[1], 9);
      b = {<<{src}};
      `checkd(b.size(), 2);
      `checkd(b[0], 'h50000000);
      `checkd(b[1], 'h90000000);
      u = {<<byte{b}};
      `checkd(u.size(), 2);
      `checkd(u[0], 'h90);
      `checkd(u[1], 'h50);
      `checkd(bounded_size(bq1_t'({<<{src}})), 2);
    end

    begin
      // Streams of a bounded queue into a fixed-size array
      int bq[$:3];
      int fa[3];
      bq = '{1, 2};
      fa = {>>{bq}};
      `checkd(fa[0], 1);
      `checkd(fa[1], 2);
      `checkd(fa[2], 0);
      fa = {<<int{bq}};
      `checkd(fa[0], 2);
      `checkd(fa[1], 1);
      `checkd(fa[2], 0);
    end

    // Bounds given by constant function calls
    begin
      int pq[$:Pkg::lim(1)];
      int cq[$:Cls::lim(0)];
      int mq[$:lim(3)];
      int ua[Pkg::lim(1)];
      pq = '{1, 2, 3, 4, 5, 6};
      cq = '{1, 2, 3, 4, 5, 6};
      mq = '{1, 2, 3, 4, 5, 6};
      `checkd(pq.size(), 4);
      `checkd(cq.size(), 5);
      `checkd(mq.size(), 3);
      `checkd($size(ua), 3);
    end

    // Bounds at and beyond the signed 32-bit boundary keep their capacity (IEEE 1800-2023 7.10)
    begin
      typedef int wide_t[$:32'h8000_0001];
      typedef int max_t[$:32'hffff_ffff];
      typedef int unbounded_t[$];
      int below_q[$:32'h7fff_ffff];
      int at_q[$:32'h8000_0000];
      wide_t above_q;
      int signed_q[$:64'sd2147483649];
      int top_q[$:32'hffff_fffe];
      max_t item;
      max_t src[$];
      unbounded_t dst[$];
      below_q = '{1, 2, 3};
      at_q = '{4, 5, 6};
      above_q.push_back(7);
      above_q.push_back(8);
      above_q.push_back(9);
      signed_q = '{10, 11, 12};
      top_q.push_front(15);
      top_q.push_front(14);
      top_q.push_front(13);
      `checkd(below_q.size(), 3);
      `checkd(below_q[2], 3);
      `checkd(at_q.size(), 3);
      `checkd(at_q[2], 6);
      `checkd(above_q.size(), 3);
      `checkd(above_q[2], 9);
      `checkd(signed_q.size(), 3);
      `checkd(signed_q[2], 12);
      `checkd(top_q.size(), 3);
      `checkd(top_q[0], 13);
      `checks($typename(below_q), "int$[$:2147483647]");
      `checks($typename(at_q), "int$[$:2147483648]");
      `checks($typename(wide_t), "int$[$:2147483649]");
      `checks($typename(signed_q), "int$[$:2147483649]");
      `checks($typename(top_q), "int$[$:4294967294]");
      `checks($typename(max_t), "int$[$:4294967295]");
      // A queue of the maximum 32-bit bound assigns to an unbounded queue
      item.push_back(16);
      src.push_back(item);
      dst = src;
      `checkd(dst.size(), 1);
      `checkd(dst[0].size(), 1);
      `checkd(dst[0][0], 16);
      `checkd(Filler#(wide_t)::fill(), 8);
      `checkd(Filler#(max_t)::fill(), 8);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
