// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Elements of rows of arrays of arrays whose sizes are solved, at an index no foreach gives:
// the element exists only once the solve gives the array and the row their sizes

class ConstElem;  // A constant element of each row a foreach gives
  rand int d[][];
  constraint c {
    d.size() == 2;
    foreach (d[i]) {
      d[i].size() == 3;
      foreach (d[i][j]) d[i][j] inside {[0 : 5]};
      d[i][0] == 4;
    }
  }
endclass

class ConstRow;  // An element of a constant row, outside a foreach
  rand int d[][];
  constraint c {
    d.size() == 2;
    foreach (d[i]) {
      d[i].size() == 3;
      foreach (d[i][j]) d[i][j] inside {[0 : 5]};
    }
    d[1][0] == 4;
    d[0][2] == d[1][0] - 1;
  }
endclass

class QueueRow;  // An element of a constant row of a queue of queues
  rand int q[$][$];
  constraint c {
    q.size() == 2;
    foreach (q[i]) {
      q[i].size() == 2;
      foreach (q[i][j]) q[i][j] inside {[0 : 5]};
    }
    q[0][1] == 3;
  }
endclass

module t;
  initial begin
    ConstElem e;
    ConstRow r;
    QueueRow q;
    int randomize_result;
    e = new;
    r = new;
    q = new;
    repeat (10) begin
      randomize_result = e.randomize();
      `checkd(randomize_result, 1);
      `checkd(e.d.size(), 2);
      foreach (e.d[i]) begin
        `checkd(e.d[i].size(), 3);
        `checkd(e.d[i][0], 4);
        foreach (e.d[i][j]) if (e.d[i][j] < 0 || e.d[i][j] > 5) `stop;
      end

      randomize_result = r.randomize();
      `checkd(randomize_result, 1);
      `checkd(r.d.size(), 2);
      `checkd(r.d[0].size(), 3);
      `checkd(r.d[1].size(), 3);
      `checkd(r.d[1][0], 4);
      `checkd(r.d[0][2], 3);

      randomize_result = q.randomize();
      `checkd(randomize_result, 1);
      `checkd(q.q.size(), 2);
      `checkd(q.q[0].size(), 2);
      `checkd(q.q[0][1], 3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
