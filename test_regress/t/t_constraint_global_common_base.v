// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Rand member objects of classes that only share a base class (as all UVM classes
// share uvm_object) do not form a cycle of rand handles: each member object is solved
// together with the container (IEEE 1800-2023 18.4), and its pre_randomize() runs
// once (18.6.2)

class Base;
endclass

class Point extends Base;
  rand bit [7:0] x;
  constraint c_x {x < 8'd100;}
endclass

class Holder extends Base;
  rand bit is_second;
  rand Point point;
  int pre_count;
  int post_count;
  constraint c_type {is_second -> point.x > 8'd50;}
  function new();
    point = new;
  endfunction
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

class Cfg extends Base;
  rand Holder first;
  rand Holder second;
  rand bit [3:0] hi;
  rand bit [3:0] lo;
  constraint c_types {
    !first.is_second;
    second.is_second;
  }
  constraint c_points {
    first.point.x == 8'd7;
    second.point.x == {hi, lo};
  }
  function new();
    first = new;
    second = new;
  endfunction
endclass

module t;
  initial begin
    automatic Cfg cfg = new;
    int randomize_result;
    repeat (10) begin
      automatic int first_pre = cfg.first.pre_count;
      automatic int second_post = cfg.second.post_count;
      randomize_result = cfg.randomize();
      `checkd(randomize_result, 1);
      `checkd(cfg.first.pre_count, first_pre + 1);
      `checkd(cfg.second.post_count, second_post + 1);
      `checkd(cfg.first.is_second, 1'b0);
      `checkd(cfg.second.is_second, 1'b1);
      `checkd(cfg.first.point.x, 8'd7);
      `checkd(cfg.second.point.x, {cfg.hi, cfg.lo});
      `checkd(cfg.second.point.x > 8'd50 && cfg.second.point.x < 8'd100, 1'b1);
    end
    // The values of rand_mode(0) members are kept and used as state
    cfg.hi.rand_mode(0);
    cfg.lo.rand_mode(0);
    cfg.hi = 4'd4;
    cfg.lo = 4'd9;
    repeat (5) begin
      randomize_result = cfg.randomize();
      `checkd(randomize_result, 1);
      `checkd(cfg.hi, 4'd4);
      `checkd(cfg.lo, 4'd9);
      `checkd(cfg.second.point.x, 8'h49);
      `checkd(cfg.first.point.x, 8'd7);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
