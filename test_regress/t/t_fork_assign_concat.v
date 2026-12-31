// DESCRIPTION: Verilator: Assignments to concatenations of variables they also read, in forks
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

class Cls;
  logic [3:0] a;
  logic [64:0] b;
  function new(logic [3:0] a, logic [64:0] b);
    this.a = a;
    this.b = b;
  endfunction
  function logic [68:0] swapped();
    if (a == 4'hf) $stop;  // So is not pure
    return {b[3:0], 61'h0, a};
  endfunction
  // Forks in methods, one in a fork
  task swap_later();
    fork
      #1{a, b} = {b[3:0], 61'h0, a};
    join_none
  endtask
  task swap_nested();
    fork
      begin
        fork
          {a, b} = swapped();
        join
        #1{a, b} = {b[3:0], 61'h0, a};
      end
    join_none
  endtask
  static task swap_other(Cls other);
    fork
      #1{other.a, other.b} = {other.b[3:0], 61'h0, other.a};
    join_none
  endtask
endclass

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  logic [3:0] a = 4'h1;
  logic [3:0] b = 4'h2;
  logic [2:0] rotated = 3'h2;
  logic [64:0] wide = 65'h1_2345_6789_abcd_ef01;

  Cls objs[3];
  initial begin
    for (int i = 0; i < 3; ++i) objs[i] = new(4'(i + 1), 65'(i + 5));
    for (int i = 0; i < 3; ++i) objs[i].swap_later();
    #2;
    for (int i = 0; i < 3; ++i) begin
      `checkh(objs[i].a, 4'(i + 5));
      `checkh(objs[i].b, 65'(i + 1));
    end
    for (int i = 0; i < 3; ++i) objs[i].swap_nested();
    #2;
    for (int i = 0; i < 3; ++i) begin
      `checkh(objs[i].a, 4'(i + 5));
      `checkh(objs[i].b, 65'(i + 1));
    end
    for (int i = 0; i < 3; ++i) Cls::swap_other(objs[i]);
    #2;
    for (int i = 0; i < 3; ++i) begin
      `checkh(objs[i].a, 4'(i + 1));
      `checkh(objs[i].b, 65'(i + 5));
    end
  end

  // A clocking output with a skew is driven in a fork
  logic [3:0] hi = 4'h0;
  logic [2:0] lo = 3'h0;
  clocking cb @(posedge clk);
    output #2 cat = {hi, lo};
  endclocking

  initial begin
    fork
      #1{a, b} = {b, a};
      begin
        automatic int k = 1;
        #1{wide[31:0], wide[64:32]} = wide + 65'(k);
      end
      repeat (2) begin
        automatic logic [2:0] n = rotated;
        #1{rotated[0], rotated[2:1]} = rotated + n;
      end
    join_none
    #3;
    `checkh(a, 4'h2);
    `checkh(b, 4'h1);
    `checkh(wide, 65'h1_abcd_ef02_91a2_b3c4);
    `checkh(rotated, 3'h4);

    // Whole and in part
    @(posedge clk) cb.cat <= 7'h5c;  // t=5, applied at t=7
    @(negedge clk);  // t=10
    `checkh(hi, 4'hb);
    `checkh(lo, 3'h4);
    hi = 4'hf;
    lo = 3'h7;
    @(posedge clk) cb.cat[4:2] <= 3'h2;  // t=15, applied at t=17
    @(negedge clk);  // t=20
    `checkh(hi, 4'hd);
    `checkh(lo, 3'h3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
