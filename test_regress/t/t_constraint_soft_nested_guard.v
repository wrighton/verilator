// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Soft constraints under nested state guards hold where their guards do, at each call, and
// yield to the constraints of a later or inline item (IEEE 1800-2023 18.5.13). The guards
// of soft items are evaluated once per level (see newHoistGuardp); these rows check that
// this keeps what each guard means, also for a hard item under a nested soft guard, so they
// pass without that hoisting too.

class Nest;
  rand bit [7:0] x0, x1, x2;
  bit g0 = 1, g1 = 1, g2 = 1;
  constraint c {
    if (g0) {
      soft x0 == 8'd10;
      if (g1) {
        soft x1 == 8'd11;
        if (g2) {soft x2 == 8'd12;} else {soft x2 == 8'd22;}
      } else {
        soft x1 == 8'd21;
      }
    }
  }
endclass

class Item;
  rand bit [3:0] v;
endclass

// A hard item under the guard of a soft one, whose support is checked only where the guard
// holds
class Mixed;
  Item a[4], h;
  bit en;
  rand bit [1:0] k;
  rand bit [3:0] x[2];
  constraint c {
    k == 2;
    if (en) {
      foreach (x[i]) {
        soft x[i] == 4'd3;
        a[k] == h;
      }
    }
  }
endclass

module t;
  initial begin
    Nest n;
    Mixed m;
    int randomize_result;
    n = new;
    randomize_result = n.randomize();
    `checkd(randomize_result, 1);
    `checkd(n.x0, 10);
    `checkd(n.x1, 11);
    `checkd(n.x2, 12);
    n.g2 = 0;
    randomize_result = n.randomize();
    `checkd(randomize_result, 1);
    `checkd(n.x1, 11);
    `checkd(n.x2, 22);
    n.g1 = 0;
    randomize_result = n.randomize();
    `checkd(randomize_result, 1);
    `checkd(n.x0, 10);
    `checkd(n.x1, 21);
    n.g1 = 1;
    n.g2 = 1;
    randomize_result = n.randomize() with {x1 == 8'd99;};
    `checkd(randomize_result, 1);
    `checkd(n.x0, 10);
    `checkd(n.x1, 99);
    `checkd(n.x2, 12);

    m = new;
    m.h = new;
    m.a[2] = m.h;
    m.en = 0;
    randomize_result = m.randomize();
    `checkd(randomize_result, 1);
    `checkd(m.k, 2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
