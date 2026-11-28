// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An item of an element constraint holding an ignored item is reported at the item itself, so
// a waiver of only that line, in the source or in a waiver file, applies

class Item;
  rand bit [6:0] v;
  rand bit [6:0] w;
  rand bit [6:0] arr[2];
  constraint ec {
    v inside {[3 : 9]};
    /* verilator lint_off CONSTRAINTIGN */ if (v > 7'd2) { /* verilator lint_on CONSTRAINTIGN */
      w != 7'd3;
      arr[1] == 7'd1;
    }
    v < 7'd10 -> {  // Waived in the .vlt file
      w < 7'd50;
      arr[0] == 7'd2;
    }
  }
endclass

class Holder;
  rand Item items[];
  constraint c_g {foreach (items[i]) items[i].v != 7'd5;}
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic int ok;
    h.items = new[3];
    foreach (h.items[i]) h.items[i] = new;
    repeat (20) begin
      ok = h.randomize();
      `checkd(ok, 1);
      foreach (h.items[i]) `checkd(h.items[i].v != 7'd5, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
