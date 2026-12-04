// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constructor's loop whose randomize() call is never reached costs the same for each
// iteration, as no call registers the variables until one is
class Item;
  rand bit [6:0] x;
  rand bit [6:0] y;
  rand bit [6:0] z;
  int failed;
  constraint c {x > 7'd100;}
  function new(int count, bit go);
    for (int i = 0; i < count; ++i) if (go && randomize() != 1) ++failed;
  endfunction
endclass

// Each constructor of a chain of classes randomizes, so each registers the variables again
// after the first: an object costs the same however many
class L0;
  rand bit [6:0] v0;
  rand bit [6:0] a0[2];
  int failed;
  constraint c0 {v0 > 7'd10; foreach (a0[i]) a0[i] > 7'd10;}
  function new();
    if (randomize() != 1) ++failed;
  endfunction
endclass
`define LEVEL(n, p) \
class L``n extends L``p; \
  rand bit [6:0] v``n; \
  rand bit [6:0] a``n[2]; \
  constraint c``n {v``n > 7'd10; foreach (a``n[i]) a``n[i] > 7'd10;} \
  function new(); \
    super.new(); \
    if (randomize() != 1) ++failed; \
  endfunction \
endclass
`LEVEL(1, 0)
`LEVEL(2, 1)
`LEVEL(3, 2)
`LEVEL(4, 3)
`LEVEL(5, 4)
`LEVEL(6, 5)
`LEVEL(7, 6)

module t;
  initial begin
    int count;
    int randomize_result;
    Item item;
    L7 chain[$];
    if (!$value$plusargs("count=%d", count)) count = 1000;
    if ($test$plusargs("chain")) begin
      repeat (count) begin
        automatic L7 l = new;
        `checkd(l.failed, 0);
        `checkd(l.v7 > 7'd10 && l.a7[1] > 7'd10 && l.a0[1] > 7'd10, 1);
        chain.push_back(l);
      end
    end
    else begin
      item = new(count, 1'b0);
      `checkd(item.failed, 0);
      randomize_result = item.randomize();
      `checkd(randomize_result, 1);
      `checkd(item.x > 7'd100, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
