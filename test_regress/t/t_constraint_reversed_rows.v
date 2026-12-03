// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Unpacked arrays of opposite range directions compared in a constraint: their elements
// correspond from the left bound of each (IEEE 1800-2023 7.6, 11.4.5)
class Rows;
  rand bit [3:0] q[$][3];
  rand bit [3:0] d[][2:0];
  constraint c_size {
    q.size() == 2;
    d.size() == 2;
  }
  constraint c {
    d[0] == q[0];
    d[1] != q[1];
    q[0][0] == 4'h1;
    q[0][1] == 4'h2;
    q[0][2] == 4'h3;
    foreach (q[1][k]) q[1][k] == 4'(k + 5);
    d[1][2] == 4'h5;
    d[1][1] == 4'h6;
  }
endclass

// A row of a non-random array a random index selects, of the opposite direction, also with
// that of a rand array whose rand_mode is off
class Indexed;
  rand bit [7:0] frame[0:1];
  bit [7:0] target[4][1:0];
  rand bit [7:0] g[0:1];
  rand bit [7:0] rt[4][1:0];
  rand int idx;
  rand int j;
  constraint c {
    idx inside {[0 : 3]};
    j inside {[0 : 3]};
    frame == target[idx];
    g == rt[j];
  }
  function new();
    foreach (target[i, k]) target[i][k] = 8'(i * 16 + k);
    foreach (rt[i, k]) rt[i][k] = 8'(i * 16 + k + 128);
  endfunction
endclass

module t;
  initial begin
    automatic Rows r = new;
    automatic Indexed x = new;
    automatic bit seen[4];
    int ok;
    repeat (10) begin
      ok = r.randomize();
      `checkd(ok, 1);
      // d[0][2] is the left element of d[0], as q[0][0] is of q[0]
      `checkd(r.d[0][2], 4'h1);
      `checkd(r.d[0][1], 4'h2);
      `checkd(r.d[0][0], 4'h3);
      `checkd(r.d[1][0] != 4'h7, 1);
    end
    x.rt.rand_mode(0);
    repeat (40) begin
      ok = x.randomize();
      `checkd(ok, 1);
      seen[x.idx] = 1'b1;
      `checkd(x.frame[0], x.target[x.idx][1]);
      `checkd(x.frame[1], x.target[x.idx][0]);
      `checkd(x.g[0], x.rt[x.j][1]);
      `checkd(x.g[1], x.rt[x.j][0]);
    end
    foreach (seen[i]) `checkd(seen[i], 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
