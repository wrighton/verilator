// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Structs of an object behind a rand handle that is off are held (IEEE 1800-2023 18.8), as
// their keys come and go: the memory for it does not grow with the keys there were

typedef struct {rand bit [6:0] x;} item_t;

class Holds;
  rand item_t d[int];
endclass

class Mid;
  rand Holds h;
endclass

class Top;
  rand Mid m;
  rand bit [6:0] y;
  constraint y_c {foreach (m.h.d[k]) y != m.h.d[k].x;}
endclass

module t;
  initial begin
    automatic Top top = new;
    int keys;
    int ok;
    if (!$value$plusargs("keys=%d", keys)) keys = 1000;
    top.m = new;
    top.m.h = new;
    top.m.h.rand_mode(0);
    // 1000 new keys a call
    for (int base = 0; base < keys; base += 1000) begin
      for (int k = base; k < base + 1000; ++k) top.m.h.d[k].x = 7'd44;
      ok = top.randomize();
      `checkd(ok, 1);
      `checkd(top.y == 7'd44, 0);
      foreach (top.m.h.d[k]) `checkd(top.m.h.d[k].x, 7'd44);
      top.m.h.d.delete();
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
