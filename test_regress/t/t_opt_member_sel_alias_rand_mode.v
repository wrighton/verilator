// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// rand_mode() sets and gets through a class handle must not be reordered

class Cls;
  static Cls obj;
  rand bit [6:0] x;
  rand bit [6:0] y;
endclass

module t;
  initial begin
    automatic Cls o = new;
    // Through a static class handle
    Cls::obj = new;
    `checkd(Cls::obj.y.rand_mode(), 1);
    `checkd(Cls::obj.x.rand_mode(), 1);
    Cls::obj.x.rand_mode(0);
    `checkd(Cls::obj.x.rand_mode(), 0);
    Cls::obj.x.rand_mode(1);
    Cls::obj.y.rand_mode(0);
    `checkd(Cls::obj.y.rand_mode(), 0);
    `checkd(Cls::obj.x.rand_mode(), 1);
    // Through a local handle
    `checkd(o.y.rand_mode(), 1);
    `checkd(o.x.rand_mode(), 1);
    o.x.rand_mode(0);
    `checkd(o.x.rand_mode(), 0);
    o.x.rand_mode(1);
    o.y.rand_mode(0);
    `checkd(o.y.rand_mode(), 0);
    `checkd(o.x.rand_mode(), 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
