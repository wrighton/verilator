// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Inner;
  rand bit [6:0] x;
endclass

class Item;
  rand bit [6:0] x;
  rand Inner in;
  function new;
    in = new;
  endfunction
endclass

class Items;
  rand Item items[3];
  bit [1:0] k = 2;
  constraint c {
    items[k].x < 10;
    items[k].in.x > 100;
  }
  function new;
    foreach (items[i]) items[i] = new;
  endfunction
endclass

class Holder;
  rand Items its;
  rand bit [6:0] y;
  constraint c {
    its.items[0].x > 50;
    y < 20;
  }
  function new;
    its = new;
  endfunction
endclass

class Cfg;
  bit [1:0] k = 2;
endclass

class CfgItems;
  rand Item items[3];
  Cfg cfg;
  Cfg cfgs[2];
  constraint c {
    items[cfg.k].x == 7'd7;
    items[cfgs[1].k ^ 2'b11].x == 7'd9;
  }
  function new;
    foreach (items[i]) items[i] = new;
    cfg = new;
    foreach (cfgs[i]) cfgs[i] = new;
  endfunction
endclass

class CfgHolder;
  rand CfgItems ci;
  constraint c {ci.items[0].x > 7'd100;}
  function new;
    ci = new;
  endfunction
endclass

class Sub;
  rand bit [1:0] r;
endclass

class RandMemberIndex;
  rand Sub o;
  rand bit [7:0] a[4];
  constraint c {a[o.r] == 8'h5a;}
  function new;
    o = new;
  endfunction
endclass

module t;
  localparam int N = 20;
  initial begin
    begin
      // Test: a constraint of a random object indexes its array by its own state variable, also
      // where the object's class is randomized directly before the class holding it
      automatic Items its = new;
      automatic Holder holder = new;
      automatic int randomize_result;
      repeat (N) begin
        randomize_result = its.randomize();
        `checkd(randomize_result, 1);
        `checkd(its.items[its.k].x < 10, 1);
        `checkd(its.items[its.k].in.x > 100, 1);
        randomize_result = holder.randomize();
        `checkd(randomize_result, 1);
        `checkd(holder.its.items[holder.its.k].x < 10, 1);
        `checkd(holder.its.items[holder.its.k].in.x > 100, 1);
        `checkd(holder.its.items[0].x > 50, 1);
        `checkd(holder.y < 20, 1);
        holder.its.k = 2'(3 - holder.its.k);
        its.k = holder.its.k;
      end
    end
    begin
      // Test: an index read through a handle that is state is state, also in a held object
      automatic CfgItems ci = new;
      automatic CfgHolder holder = new;
      automatic int randomize_result;
      randomize_result = ci.randomize();
      `checkd(randomize_result, 1);
      `checkd(ci.items[2].x, 7);
      `checkd(ci.items[1].x, 9);
      randomize_result = holder.randomize();
      `checkd(randomize_result, 1);
      `checkd(holder.ci.items[2].x, 7);
      `checkd(holder.ci.items[1].x, 9);
      `checkd(holder.ci.items[0].x > 7'd100, 1'b1);
    end
    begin
      // Test: a random member of a random object as an index stays random
      automatic RandMemberIndex rmi = new;
      automatic int randomize_result;
      automatic bit [3:0] seen = '0;
      repeat (4 * N) begin
        randomize_result = rmi.randomize();
        `checkd(randomize_result, 1);
        `checkd(rmi.a[rmi.o.r], 8'h5a);
        seen[rmi.o.r] = 1'b1;
      end
      `checkd(seen, 4'hf);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
