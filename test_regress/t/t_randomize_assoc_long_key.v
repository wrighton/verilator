// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Keys of an associative array that differ only after many characters are distinct keys
// (IEEE 1800-2023 7.8.1), also of the rand arrays the solver names their elements by

class Item;
  rand bit [6:0] w;
endclass

class Inner;
  rand bit [6:0] m[string];
  function new;
    m["1234567890123456A"] = 0;
    m["1234567890123456BC"] = 0;
  endfunction
endclass

class Holder;
  rand bit [6:0] vals[string];
  rand bit [6:0] consts[string];
  rand Item objs[string];
  rand Item free[string];
  rand Inner inner;
  constraint c_vals {
    foreach (vals[k]) vals[k] == 7'(k.len());
    // A key the array does not hold is another key still, of the default value
    vals["a key the array does not hold"] == 7'd0;
  }
  // The same keys of a member object's array, solved with the others
  constraint c_inner {foreach (inner.m[k]) inner.m[k] == 7'(k.len() + 1);}
  constraint c_consts {
    consts["1234567890123456ZZZ"] == 7'd77;
    consts["1234567890123456ZZ"] == 7'd78;
  }
  constraint c_objs {foreach (objs[k]) objs[k].w == 7'(k.len());}
  function new;
    vals["1234567890123456A"] = 0;
    vals["1234567890123456BC"] = 0;
    vals["a key of more than thirty-two characters, A"] = 0;
    vals["a key of more than thirty-two characters, BC"] = 0;
    consts["1234567890123456ZZZ"] = 0;
    consts["1234567890123456ZZ"] = 0;
    objs["1234567890123456A"] = new;
    objs["1234567890123456BC"] = new;
    free["1234567890123456A"] = new;
    free["1234567890123456BC"] = new;
    inner = new;
  endfunction
endclass

// An object whose keys change from call to call
class Churn;
  rand bit [6:0] m[string];
  constraint c {foreach (m[k]) m[k] == 7'(k.len());}
endclass

module t;
  initial begin
    automatic Holder h = new;
    int ok;
    automatic int nDiffer = 0;
    repeat (32) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.vals["1234567890123456A"], 17);
      `checkd(h.vals["1234567890123456BC"], 18);
      `checkd(h.vals["a key of more than thirty-two characters, A"], 43);
      `checkd(h.vals["a key of more than thirty-two characters, BC"], 44);
      `checkd(h.consts["1234567890123456ZZZ"], 77);
      `checkd(h.consts["1234567890123456ZZ"], 78);
      `checkd(h.objs["1234567890123456A"].w, 17);
      `checkd(h.objs["1234567890123456BC"].w, 18);
      `checkd(h.inner.m["1234567890123456A"], 18);
      `checkd(h.inner.m["1234567890123456BC"], 19);
      if (h.free["1234567890123456A"].w != h.free["1234567890123456BC"].w) ++nDiffer;
    end
    // Unconstrained, the two objects are randomized each on its own
    `checkd(nDiffer > 0, 1);
    begin
      automatic Churn c = new;
      automatic longint held = 0;
      for (int r = 0; r < 64; ++r) begin
        c.m.delete();
        for (int i = 0; i < 4; ++i) c.m[$sformatf("churning key %0d of call %0d", i, r)] = 0;
        ok = c.randomize();
        `checkd(ok, 1);
        foreach (c.m[k]) `checkd(c.m[k], 7'(k.len()));
`ifdef VERILATOR
        if (r == 0) held = $c64("VlRandomStringKeys::held()");
`endif
      end
`ifdef VERILATOR
      // The keys held are those of the last calls, not of every call
      held = $c64("VlRandomStringKeys::held()") - held;
      `checkd(held >= 0 && held <= 8, 1);
      held = $c64("VlRandomStringKeys::held()");
`endif
      begin
        // A copy holds the keys of its last call too
        automatic Churn d = new c;
        ok = d.randomize();
        `checkd(ok, 1);
        foreach (d.m[k]) `checkd(d.m[k], 7'(k.len()));
`ifdef VERILATOR
        `checkd($c64("VlRandomStringKeys::held()") - held, 4);
`endif
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
