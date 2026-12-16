// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Fixed-size arrays of bounded queues of rows, assigned from arrays of rows in the other
// direction: each element keeps its left-to-right position (IEEE 1800-2023 7.6), and a
// bounded queue discards rows beyond its upper index (IEEE 1800-2023 7.10.5)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  initial begin
    int base;
    int fu[0:1][$][0:1];
    int du[][$][0:1];
    int qu[$][$][0:1];
    int fb[0:1][$:2][1:0];
    int fbd[1:0][$:2][1:0];
    base = $urandom_range(5, 5);
    // Rows that read the same in either direction, with values and a length of each position
    foreach (fu[i]) begin
      for (int j = 0; j <= i; ++j) fu[i].push_back('{2{base + i + 10 * j}});
    end
    fb = fu;
    `checkd(fb[0].size(), 1);
    `checkd(fb[0][0][0], base);
    `checkd(fb[1].size(), 2);
    `checkd(fb[1][1][1], base + 11);
    fbd = fu;
    `checkd(fbd[1].size(), 1);
    `checkd(fbd[1][0][1], base);
    `checkd(fbd[0].size(), 2);
    `checkd(fbd[0][1][0], base + 11);
    du = new[2];
    foreach (du[i]) begin
      for (int j = 0; j < 2 - i; ++j) du[i].push_back('{2{base + 100 + i + 10 * j}});
    end
    fbd = du;
    `checkd(fbd[1].size(), 2);
    `checkd(fbd[1][1][0], base + 110);
    `checkd(fbd[0].size(), 1);
    `checkd(fbd[0][0][1], base + 101);
    qu.push_back(du[1]);
    qu.push_back(du[0]);
    fb = qu;
    `checkd(fb[0].size(), 1);
    `checkd(fb[0][0][1], base + 101);
    `checkd(fb[1].size(), 2);
    `checkd(fb[1][1][0], base + 110);
    // An empty element, and one with rows beyond the upper index of its bounded queue
    fu[0].delete();
    for (int j = 2; j < 4; ++j) fu[1].push_back('{2{base + 1 + 10 * j}});
    fbd = fu;
    `checkd(fbd[1].size(), 0);
    `checkd(fbd[0].size(), 3);
    `checkd(fbd[0][2][1], base + 21);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
