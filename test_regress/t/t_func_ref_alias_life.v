// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A value assigned to an argument passed by reference, or to a variable one aliases, is read
// through another reference to it before it is assigned again (IEEE 1800-2023 13.5.2)
class Holder;
  int f;
  function int readVia(const ref int r);
    f = 71;
    readVia = r;
    f = 73;
  endfunction
  function int readUnder(const ref int r, input bit c);
    f = 81;
    if (c) readUnder = r;
    f = 83;
  endfunction
  function int writeVia(ref int r);
    f = 91;
    r = 92;
    writeVia = f;
  endfunction
  function int readSecond(input int a, const ref int r);
    f = a;
    readSecond = r;
    f = 0;
  endfunction
endclass

class Statics;
  static int sg;
  static function int readVia(const ref int r);
    sg = 5;
    readVia = r;
    sg = 7;
  endfunction
endclass

module t;
  int q[$];
  int seen;
  task automatic change(ref int x, ref int u[$], output int s);
    x = 51;
    s = u[0];
    x = 53;
  endtask
  initial begin
    q.push_back(42);
    change(q[0], q, seen);
    `checkd(seen, 51);
    `checkd(q[0], 53);
    seen = Statics::readVia(Statics::sg);
    `checkd(seen, 5);
    `checkd(Statics::sg, 7);
    begin
      automatic Holder h = new;
      h.f = 42;
      seen = h.readVia(h.f);
      `checkd(seen, 71);
      `checkd(h.f, 73);
      seen = h.readUnder(h.f, 1'b1);
      `checkd(seen, 81);
      seen = h.writeVia(h.f);
      `checkd(seen, 92);
      seen = h.readSecond(61, h.f);
      `checkd(seen, 61);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
