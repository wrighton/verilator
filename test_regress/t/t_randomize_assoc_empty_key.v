// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An empty string is a key of an associative array like any other (IEEE 1800-2023 7.8.1), also
// of the rand arrays the solver names their elements by, and so are keys of any characters

class Item;
  rand bit [3:0] w;
endclass

class Holder;
  rand bit [7:0] vals[string];
  rand Item objs[string];
  constraint c_vals {
    foreach (vals[k]) vals[k] < 8'(k.len() + 10);
    vals[""] == 8'd5;
  }
  constraint c_objs {foreach (objs[k]) objs[k].w == 4'(k.len());}
  function new;
    vals[""] = 0;
    vals["q"] = 0;
    vals[" a|\"b\\c#"] = 0;
    objs[""] = new;
    objs["q"] = new;
    objs[" a|\"b\\c#"] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    int ok;
    repeat (8) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.vals[""], 5);
      `checkd(h.vals["q"] < 11, 1);
      `checkd(h.vals[" a|\"b\\c#"] < 18, 1);
      `checkd(h.objs[""].w, 0);
      `checkd(h.objs["q"].w, 1);
      `checkd(h.objs[" a|\"b\\c#"].w, 8);
    end
    // As a number, an empty string is 0, which no other string is (IEEE 1800-2023 6.16)
    foreach (h.vals[k]) begin
      automatic string fmt = "%x";  // Run time format, as of a string not only literals
      if (k == "") `checks($sformatf(fmt, k), "00");
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
