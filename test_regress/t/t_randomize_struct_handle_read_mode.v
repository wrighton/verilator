// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// After randomize() fails on a read through a class handle in a rand unpacked struct, not
// supported yet, calls with that constraint off, or with rand_mode changes, also fail, leaving
// every variable unchanged (IEEE 1800-2023 18.6.3): the other constraint reads a member of a
// struct holding a class handle, which a solve of the struct would take as a variable

class Obj;
  rand bit [3:0] x;
endclass

typedef struct {
  rand Obj h;
  rand bit [3:0] y;
} st_t;

class Holder;
  rand st_t s;
  rand st_t sa[2];
  rand bit [3:0] k;
  constraint good {
    k == 4'd7;
    s.y == 4'd3;
  }
  constraint bad {sa[1].h.x == k;}
endclass

module t;
  initial begin
    automatic Holder h = new;
    int ok;
    h.s.h = new;
    h.sa[1].h = new;
    for (int i = 0; i < 6; ++i) begin
      h.bad.constraint_mode(i % 2 == 0);
      h.k.rand_mode(i < 4);
      h.k = 4'd1;
      h.s.y = 4'd2;
      h.s.h.x = 4'd5;
      h.sa[1].h.x = 4'd5;
      ok = h.randomize();
      `checkd(ok, 0);
      `checkd(h.k, 1);
      `checkd(h.s.y, 2);
      `checkd(h.s.h.x, 5);
      `checkd(h.sa[1].h.x, 5);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
