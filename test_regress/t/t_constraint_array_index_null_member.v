// DESCRIPTION: Verilator: Random index into a handle array reading through a null member handle
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

class Sub;
  int f;
endclass

class Item;
  Sub sub;
endclass

// Test: an element whose member handle is null reads as zero, like a nonexistent one
class Holder;
  Item items[3];
  rand int idx;
  constraint c {
    idx inside {[0:2]};
    items[idx].sub.f == 3;
  }
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic int randomize_result;
    foreach (h.items[i]) h.items[i] = new;
    h.items[0].sub = new;
    h.items[0].sub.f = 1;
    h.items[2].sub = new;
    h.items[2].sub.f = 3;
    repeat (10) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.idx, 2);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
