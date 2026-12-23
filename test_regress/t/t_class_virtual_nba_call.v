// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A function called after a nonblocking update of a variable in the same block reads the value
// from before the update (IEEE 1800-2023 10.4.2), also when reached through a context DPI import
// calling an export, through a function calling a virtual method, and through a class method
// calling a context DPI import

package pk;
  bit [6:0] q = 7'h21;
  class Base;
    virtual function bit [6:0] get();
      return 7'h0;
    endfunction
    function bit [6:0] outer();
      return get();
    endfunction
  endclass
  class Derived extends Base;
    virtual function bit [6:0] get();
      return q;
    endfunction
  endclass
endpackage

module t;
  import pk::*;
  import "DPI-C" context function int c_get_d();
  import "DPI-C" context function int c_get_d2();
  export "DPI-C" function get_d;
  export "DPI-C" function get_d2;

  logic clk = 0;
  initial forever #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  bit [30:0] d = 31'h100;
  function int get_d();
    return int'(d);
  endfunction
  bit [30:0] d2 = 31'h300;
  function int get_d2();
    return int'(d2);
  endfunction

  class Caller;
    function int via();
      return c_get_d2();
    endfunction
  endclass

  Base h;
  Caller c;
  initial begin
    automatic Derived dv = new;
    h = dv;
    c = new;
  end

  // A context DPI import called directly
  int p0, o0 = 0, e0 = 0;
  always @(posedge clk) begin
    p0 = int'(d);
    d <= d + 31'h7;
    o0 <= c_get_d();
    e0 <= p0;
  end

  // A virtual method reached through another method
  bit [6:0] p1, o1 = 0, e1 = 0;
  always @(posedge clk) begin
    p1 = q;
    q <= q + 7'h3;
    o1 <= h.outer();
    e1 <= p1;
  end

  // A context DPI import reached through a class method
  int p2, o2 = 0, e2 = 0;
  always @(posedge clk) begin
    p2 = int'(d2);
    d2 <= d2 + 31'h5;
    o2 <= c.via();
    e2 <= p2;
  end

  always @(negedge clk) begin
    if (cyc > 0) begin
      `checkh(o0, e0);
      `checkh(o1, e1);
      `checkh(o2, e2);
    end
    if (cyc == 8) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
