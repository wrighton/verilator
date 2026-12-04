// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Reductions in constraints of rows of dynamic arrays and queues of arrays, selected by a
// state index (IEEE 1800-2023 18.5.8.2: the reduction is the expression over the row's
// elements)


// Rows of random sizes, and reductions with 'with'
class Cls;
  rand bit [7:0] a[][];
  rand bit [7:0] x;
  rand shortint b[][];
  int prod[] = '{24, 14, 45};
  constraint c_size {
    a.size() == 4;
    foreach (a[i]) a[i].size() inside {[2 : 5]};
    b.size() == prod.size();
    foreach (b[i]) b[i].size() == 3 - i / 2;
  }
  constraint c_a {
    foreach (a[i]) {
      if (i > 0) a[i].sum() == a[i-1].sum() + 8'd5;
      a[i].xor() == (x ^ 8'(i));
      a[i].or() with (item & 8'h3c) == 8'h3c;
    }
  }
  constraint c_b {
    foreach (b[i, j]) b[i][j] inside {[-6 : 9]};
    foreach (b[i]) {
      b[i].product() with (10'(item)) == 10'(prod[i]);
      b[i].and() with (item.index == 0 ? 16'hffff : ~item) != 0;
    }
  }
endclass

// Rows of a queue of queues, and a row selected by a constant outside a foreach
class QueueRows;
  rand int q[$][$];
  rand int d[][];
  constraint c_q {
    q.size() == 2;
    foreach (q[i]) {
      q[i].size() == 3;
      foreach (q[i][j]) q[i][j] inside {[0 : 5]};
      q[i].sum() == 6 + i;
    }
    q[1].product() == 0;
  }
  constraint c_d {
    d.size() == 2;
    foreach (d[i]) {
      d[i].size() == 3;
      foreach (d[i][j]) d[i][j] inside {[0 : 5]};
    }
    d[1].sum() == 12;
  }
endclass

// Rows of the sizes the constructor gives, no size solved
class StateSizes;
  rand int unsigned d[][];
  function new();
    d = new[2];
    foreach (d[i]) d[i] = new[i + 2];
  endfunction
  constraint c {
    foreach (d[i, j]) d[i][j] < 20;
    foreach (d[i]) d[i].sum() == 10 * (i + 1);
    d[1].sum() with (item.index == 0 ? item : 0) == 7;
  }
endclass

// Rows of arrays the solve does not randomize, of any kind, at state indices
class StateRows;
  int db[int][$];
  int qq[$][$];
  rand int x;
  function new();
    db[5] = '{3, 5, 7};
    qq = '{'{1, 2}, '{4, 6}};
  endfunction
  constraint c {
    x inside {[0 : 9]};
    db[5].sum() with (int'(item == x)) == 0;
    qq[$].sum() with (int'(item == x)) == 0;
  }
endclass

module t;

  Cls c;
  QueueRows q;
  StateSizes s;
  StateRows r;

  task automatic check_cls();
    bit [7:0] last_sum;
    `checkd(c.a.size(), 4);
    foreach (c.a[i]) begin
      bit [7:0] sum = 0;
      bit [7:0] xors = 0;
      bit [7:0] ors = 0;
      if (!(c.a[i].size() inside {[2 : 5]})) `stop;
      foreach (c.a[i][j]) begin
        sum += c.a[i][j];
        xors ^= c.a[i][j];
        ors |= c.a[i][j];
      end
      if (i > 0) `checkd(sum, 8'(last_sum + 5));
      last_sum = sum;
      `checkd(xors, 8'(c.x ^ i));
      `checkd(ors[5:2], 4'hf);
    end
    `checkd(c.b.size(), 3);
    foreach (c.b[i]) begin
      int prod = 1;
      bit [15:0] ands = '1;
      `checkd(c.b[i].size(), 3 - i / 2);
      foreach (c.b[i][j]) begin
        if (!(c.b[i][j] inside {[-6 : 9]})) `stop;
        prod *= int'(c.b[i][j]);
        if (j != 0) ands &= ~c.b[i][j];
      end
      `checkd(prod, c.prod[i]);
      if (ands == 0) `stop;
    end
  endtask

  initial begin
    c = new;
    q = new;
    s = new;
    r = new;
    repeat (10) begin
      if (c.randomize() == 0) `stop;
      check_cls();

      if (q.randomize() == 0) `stop;
      `checkd(q.q.size(), 2);
      foreach (q.q[i]) begin
        `checkd(q.q[i].size(), 3);
        `checkd(q.q[i][0] + q.q[i][1] + q.q[i][2], 6 + i);
      end
      `checkd(q.q[1][0] * q.q[1][1] * q.q[1][2], 0);
      `checkd(q.d[1][0] + q.d[1][1] + q.d[1][2], 12);

      if (s.randomize() == 0) `stop;
      `checkd(s.d[0][0] + s.d[0][1], 10);
      `checkd(s.d[1][0], 7);
      `checkd(s.d[1][1] + s.d[1][2], 13);

      if (r.randomize() == 0) `stop;
      if (r.x inside {3, 5, 7, 4, 6}) `stop;
    end
    r.db[5] = '{0, 1, 2, 9};
    r.qq.push_back('{3, 4, 5, 7, 8});
    if (r.randomize() == 0) `stop;
    `checkd(r.x, 6);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
