// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A queue element of a multi-dimensional unpacked array, or a queue member of a struct element,
// passed to a ref or const ref queue argument, and an element below a queue, dynamic or
// associative dimension under a fixed one passed to a ref or const ref argument. The fixed
// dimensions are not powers of two, so an index may be out of range.

typedef struct {
  realtime s;
  realtime e;
} span_t;

typedef struct {int q[$];} holder_t;

class M;
  span_t spans1[2][$];
  span_t spans2[2][3][$];
  span_t spans3[3][2][3][$];
  holder_t h[3];

  function int count(const ref span_t q[$]);
    return q.size();
  endfunction
  function void add(ref span_t q[$], input realtime s);
    q.push_back('{s, s + 1.0});
  endfunction

  function int both(int p, int v);
    return count(spans1[p]) + count(spans2[p][v]);
  endfunction
  function int count3(int a, int b, int c);
    return count(spans3[a][b][c]);
  endfunction
  function void add3(int a, int b, int c, realtime s);
    add(spans3[a][b][c], s);
  endfunction

  function int counth(int i);
    return hsize(h[i].q);
  endfunction
  function void addh(int i, int v);
    hpush(h[i].q, v);
  endfunction
  static function int hsize(const ref int q[$]);
    return q.size();
  endfunction
  static function void hpush(ref int q[$], input int v);
    q.push_back(v);
  endfunction

  // Elements in all of spans3
  function int total3();
    int n = 0;
    foreach (spans3[a, b, c]) n += spans3[a][b][c].size();
    return n;
  endfunction
endclass

module t;
  int mq[3][3][$];
  int q2[3][$][2];
  int d2[3][][2];
  int a2[3][int][2];

  function automatic int msize(const ref int q[$]);
    return q.size();
  endfunction
  task automatic mpush(ref int q[$], input int v);
    q.push_back(v);
  endtask
  task automatic mpush_noinline(ref int q[$], input int v);
    // verilator no_inline_task
    q.push_back(v);
  endtask
  function automatic int rd(const ref int x);
    return x;
  endfunction
  task automatic wr(ref int x, input int v);
    x = v;
  endtask

  initial begin
    automatic M o = new;
    int i, j;

    // The reported case: const ref to an element of a 1-D and a 2-D array of queues
    o.spans2[1][2].push_back('{1.0, 2.0});
    o.spans1[1].push_back('{3.0, 4.0});
    `checkd(o.both(1, 2), 2);
    `checkd(o.both(1, 1), 1);

    // Written through a ref argument, from outside the class
    i = 0;
    j = 1;
    o.add(o.spans2[i][j], 5.0);
    `checkd(o.spans2[0][1].size(), 1);
    `checkr(o.spans2[0][1][0].e, 6.0);
    `checkd(o.spans2[1][2].size(), 1);
    `checkd(o.both(0, 1), 1);

    // Three dimensions; an index out of range reads an empty queue and writes nothing
    o.add3(2, 1, 2, 7.0);
    o.add3(2, 1, 2, 8.0);
    `checkd(o.count3(2, 1, 2), 2);
    `checkr(o.spans3[2][1][2][1].s, 8.0);
    `checkd(o.count3(2, 1, 1), 0);
    `checkd(o.count3(2, 1, 3), 0);
    o.add3(2, 1, 3, 9.0);
    o.add3(3, 0, 0, 9.0);
    `checkd(o.total3(), 2);

    // A queue member of a struct element
    o.addh(2, 11);
    o.addh(2, 12);
    `checkd(o.counth(2), 2);
    `checkd(o.h[2].q[1], 12);
    `checkd(o.counth(1), 0);

    // Module tasks, inlined and not
    i = 2;
    j = 1;
    mpush(mq[i][j], 21);
    mpush_noinline(mq[i][j], 22);
    `checkd(msize(mq[i][j]), 2);
    `checkd(mq[2][1][1], 22);
    `checkd(msize(mq[1][2]), 0);

    // An element below a queue, dynamic or associative dimension, read through a const ref
    // and written through a ref argument
    q2[2].push_back('{0, 0});
    q2[2].push_back('{0, 0});
    d2[1] = new[3];
    a2[2][-7] = '{0, 0};
    i = 2;
    j = 1;
    wr(q2[i][1][j], 31);
    wr(d2[1][i][j], 32);
    wr(a2[i][-7][j], 33);
    `checkd(q2[2][1][1], 31);
    `checkd(d2[1][2][1], 32);
    `checkd(a2[2][-7][1], 33);
    `checkd(rd(q2[i][1][j]), 31);
    `checkd(rd(d2[1][i][j]), 32);
    `checkd(rd(a2[i][-7][j]), 33);
    `checkd(rd(q2[i][0][j]), 0);
    `checkd(rd(q2[i + 1][0][j]), 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
