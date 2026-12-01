// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A task not inlined, as a reference argument is a select, calling a method reading a member of
// its object

package p;
  class res #(
      type T = int
  );
    T val;
    function T read();
      return val;
    endfunction
    static function bit read_by_name(output T v);
      res #(T) r = new;
      v = r.read();
      return 1;
    endfunction
  endclass
  class Num;
    int x = 3;
  endclass
  task automatic init_q(ref int q[], ref int other[], input int inst = 0);
    Num e;
    if (!res#(Num)::read_by_name(e)) $stop;
    q = new[2 + inst];
    other = new[1];
  endtask
  // Suspends between reading the member and writing the argument
  task automatic count_q(ref int q[], input int n);
    res #(int) r = new;
    r.val = n;
    #1;
    q = new[r.read()];
  endtask
endpackage

class Inner;
  int sizes[];
endclass
class Outer;
  Inner inner = new;
  static Outer inst = new;
endclass
class Deep;
  Outer cfg = new;
endclass
class Runner;
  Outer cfg = new;
  Deep d = new;
  int made[];
  task body();
    p::init_q(.q(cfg.inner.sizes), .other(made));
    p::init_q(.q(d.cfg.inner.sizes), .other(made), .inst(1));
    p::init_q(.q(Outer::inst.inner.sizes), .other(made), .inst(2));
  endtask
endclass

module t;
  initial begin
    automatic Runner s = new;
    automatic Outer c1 = new;
    automatic Outer c2 = new;
    s.body();
    `checkd(s.cfg.inner.sizes.size(), 2);
    `checkd(s.d.cfg.inner.sizes.size(), 3);
    `checkd(Outer::inst.inner.sizes.size(), 4);
    `checkd(s.made.size(), 1);
    fork
      p::count_q(c1.inner.sizes, 5);
      p::count_q(c2.inner.sizes, 7);
    join
    `checkd(c1.inner.sizes.size(), 5);
    `checkd(c2.inner.sizes.size(), 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
