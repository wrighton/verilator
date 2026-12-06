// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Sizes of elements of an array of arrays the class constraints read too
class Both;
  rand int qq[2][$];
  constraint size_c {
    qq[1].size() == 1;
    soft qq[0].size() != 0;
  }
endclass

// The sizes of elements of one the class constraints do not read
class WithOnly;
  rand int qq[2][$];
  rand bit [3:0] x;
  constraint x_c {x < 8;}
endclass

// A soft constraint on the size of an element, of a lower priority than one of a randomize()
// with
class Soft;
  rand int qq[2][$];
  constraint size_c {soft qq[0].size() == 2;}
endclass

// A soft constraint on the size of an element a 'disable soft' removes
class Disabled;
  rand int qq[2][$];
  rand bit [3:0] x;
endclass

// Under a condition reading the index of another foreach, so in force wherever the
// with-block is
class Other;
  rand int qq[2][$];
  rand bit pp[2];
endclass

// With the size of an array solved first, and a randc variable, so without a retry of that
class Cycle;
  rand int qq[2][$];
  rand int q[$];
  randc bit [1:0] r;
endclass

// Of a rand member object, and read by a reduction, at a state index, and of the caller
class Holder;
  rand WithOnly h;
  rand int qq[3][$];
  int idx;
  function new();
    h = new;
  endfunction
endclass

class Caller;
  int qq[2][$];
  function int randomize_holder(Holder o);
    qq[1] = '{1, 2, 3};
    return o.randomize() with {qq[1].size() == local:: qq[1].size();};
  endfunction
endclass

// Of a dynamic array of queues
class Dyn;
  rand int dd[][$];
  constraint size_c {dd.size() == 2;}
endclass

module t;
  initial begin
    automatic Both b = new;
    automatic WithOnly w = new;
    automatic Soft s = new;
    automatic Dyn d = new;
    automatic Cycle c = new;
    automatic Disabled ds = new;
    automatic Other ot = new;
    automatic Holder o = new;
    automatic Caller cl = new;
    automatic int randomize_result;
    randomize_result = b.randomize() with {qq[1].size() == 1;};
    `checkd(randomize_result, 1);
    `checkd(b.qq[1].size(), 1);
    `checkd(b.qq[0].size() != 0, 1'b1);
    randomize_result = w.randomize() with {qq[1].size() == 2;};
    `checkd(randomize_result, 1);
    `checkd(w.qq[1].size(), 2);
    `checkd(w.x < 8, 1'b1);
    randomize_result = w.randomize() with {foreach (qq[i]) qq[i].size() == i + 1;};
    `checkd(randomize_result, 1);
    `checkd(w.qq[0].size(), 1);
    `checkd(w.qq[1].size(), 2);
    // An element without a constraint on its size keeps it
    randomize_result = w.randomize() with {qq[0].size() == 3;};
    `checkd(randomize_result, 1);
    `checkd(w.qq[0].size(), 3);
    `checkd(w.qq[1].size(), 2);
    randomize_result = w.randomize() with {
      x == 1 -> qq[0].size() == 4;
      x != 1 -> qq[0].size() == 5;
    };
    `checkd(randomize_result, 1);
    `checkd(w.qq[0].size(), w.x == 1 ? 4 : 5);
    randomize_result = s.randomize();
    `checkd(randomize_result, 1);
    `checkd(s.qq[0].size(), 2);
    randomize_result = s.randomize() with {soft qq[0].size() == 4;};
    `checkd(randomize_result, 1);
    `checkd(s.qq[0].size(), 4);
    randomize_result = ot.randomize() with {
      pp[1] == 1;
      foreach (pp[j]) if (pp[j]) qq[0].size() == 2;
    };
    `checkd(randomize_result, 1);
    `checkd(ot.qq[0].size(), 2);
    `checkd(ot.qq[1].size(), 0);
    randomize_result = ds.randomize() with {soft (qq[0].size() == 3 && x == 1);};
    `checkd(randomize_result, 1);
    `checkd(ds.qq[0].size(), 3);
    for (int i = 0; i < 8; ++i) begin
      ds.qq[0] = '{};
      randomize_result = ds.randomize() with {
        soft (qq[0].size() inside {[1 : 4]} && x == 1);
        disable soft x;
        x == 1;
      };
      `checkd(randomize_result, 1);
      `checkd(ds.qq[0].size(), 0);
    end
    randomize_result = c.randomize() with {
      q.size() == 1;
      qq[1].size() == 2;
    };
    `checkd(randomize_result, 1);
    `checkd(c.q.size(), 1);
    `checkd(c.qq[1].size(), 2);
    randomize_result = o.randomize() with {foreach (h.qq[i]) h.qq[i].size() == 2;};
    `checkd(randomize_result, 1);
    `checkd(o.h.qq[0].size(), 2);
    `checkd(o.h.qq[1].size(), 2);
    randomize_result = o.randomize() with {
      qq.sum() with (item.size()) == 6;
      foreach (qq[i]) qq[i].size() == 2;
    };
    `checkd(randomize_result, 1);
    `checkd(o.qq[2].size(), 2);
    o.idx = 2;
    randomize_result = o.randomize() with {qq[idx].size() == 4;};
    `checkd(randomize_result, 1);
    `checkd(o.qq[2].size(), 4);
    `checkd(o.qq[0].size(), 2);
    randomize_result = cl.randomize_holder(o);
    `checkd(randomize_result, 1);
    `checkd(o.qq[1].size(), 3);
    `checkd(cl.qq[1].size(), 3);
    randomize_result = d.randomize() with {dd[1].size() == 3;};
    `checkd(randomize_result, 1);
    `checkd(d.dd.size(), 2);
    `checkd(d.dd[1].size(), 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
