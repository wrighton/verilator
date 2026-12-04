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

class RowSums;
  rand int unsigned d[][];
  rand bit e[][];
  rand int k[];
  bit zero_row[3] = '{0, 1, 0};
  int unsigned total = 100;

  constraint c_d {
    d.size() == 3;
    foreach (d[i]) {
      d[i].size() == 4;
      foreach (d[i][j]) d[i][j] <= total;
      if (zero_row[i]) {
        d[i].sum() == 0;
      } else {
        d[i].sum() == total;
      }
    }
  }
  constraint c_e {
    e.size() == 3;
    k.size() == 3;
    foreach (e[i]) {
      e[i].size() == 5;
      k[i] inside {[1 : 5]};
      e[i].sum() with (int'(item)) == k[i];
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
  initial begin
    RowSums r;
    QueueRows q;
    StateSizes s;
    StateRows st;
    int randomize_result;
    int sum;
    r = new;
    q = new;
    s = new;
    st = new;
    repeat (10) begin
      randomize_result = r.randomize();
      `checkd(randomize_result, 1);
      `checkd(r.d.size(), 3);
      foreach (r.d[i]) begin
        `checkd(r.d[i].size(), 4);
        sum = 0;
        foreach (r.d[i][j]) sum += r.d[i][j];
        `checkd(sum, r.zero_row[i] ? 0 : r.total);
      end
      `checkd(r.e.size(), 3);
      foreach (r.e[i]) begin
        `checkd(r.e[i].size(), 5);
        sum = 0;
        foreach (r.e[i][j]) sum += int'(r.e[i][j]);
        `checkd(sum, r.k[i]);
      end

      randomize_result = q.randomize();
      `checkd(randomize_result, 1);
      `checkd(q.q.size(), 2);
      foreach (q.q[i]) begin
        `checkd(q.q[i].size(), 3);
        sum = 0;
        foreach (q.q[i][j]) sum += q.q[i][j];
        `checkd(sum, 6 + i);
      end
      if (!(0 inside {q.q[1]})) `stop;
      `checkd(q.d.size(), 2);
      `checkd(q.d[1].size(), 3);
      `checkd(q.d[1][0] + q.d[1][1] + q.d[1][2], 12);

      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      `checkd(s.d[0].size(), 2);
      `checkd(s.d[1].size(), 3);
      `checkd(s.d[0][0] + s.d[0][1], 10);
      `checkd(s.d[1][0] + s.d[1][1] + s.d[1][2], 20);
      `checkd(s.d[1][0], 7);

      randomize_result = st.randomize();
      `checkd(randomize_result, 1);
      if (!(st.x inside {0, 1, 2, 8, 9})) `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
