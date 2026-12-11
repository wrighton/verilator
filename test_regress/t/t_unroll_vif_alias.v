// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Reads by name in an unrolled loop of a variable written through a virtual interface or a class
// handle

interface ifc;
  logic [30:0] a;
endinterface

class Holder;
  virtual ifc v;
endclass

class Cls;
  logic [30:0] x;
  // Through a handle to the same object
  function logic [30:0] run(Cls other);
    logic [30:0] sum = 0;
    for (int k = 0; k < 3; ++k) begin
      x = 1;
      other.x = 5;
      sum += x;
    end
    return sum;
  endfunction
endclass

module t;
  ifc i1 ();
  ifc i2 ();

  // Through a virtual interface variable
  initial begin
    virtual ifc v1;
    logic [30:0] sum;
    v1 = i1;
    sum = 0;
    for (int k = 0; k < 5; k += 2) begin
      i1.a = 1;
      v1.a = 5;
      sum += i1.a;
    end
    `checkh(sum, 31'hf);
  end

  // Through a virtual interface argument of a task and of a function called in the loop
  task automatic poke(virtual ifc v);
    v.a = 5;
  endtask
  function automatic void fpoke(virtual ifc v);
    v.a = 7;
  endfunction
  initial begin
    logic [30:0] sum;
    #1;
    sum = 0;
    for (int k = 0; k < 3; ++k) begin
      i1.a = 1;
      poke(i1);
      sum += i1.a;
      i1.a = 2;
      fpoke(i1);
      sum += i1.a;
    end
    `checkh(sum, 31'h24);
  end

  // Through a virtual interface held in an object, and in an array
  initial begin
    Holder h;
    virtual ifc va[2];
    logic [30:0] sum;
    #2;
    h = new;
    h.v = i1;
    va[0] = i2;
    va[1] = i1;
    sum = 0;
    for (int k = 0; k < 3; ++k) begin
      i1.a = 1;
      h.v.a = 5;
      sum += i1.a;
      i1.a = 2;
      va[1].a = 7;
      sum += i1.a;
    end
    `checkh(sum, 31'h24);
  end

  // A loop condition reading the variable written through the virtual interface
  initial begin
    virtual ifc v1;
    int iters;
    #3;
    v1 = i1;
    i1.a = 0;
    iters = 0;
    for (int k = 0; i1.a < 3; ++k) begin
      v1.a = i1.a + 1;
      ++iters;
      if (k > 10) break;
    end
    `checkh(iters, 3);
  end

  // A write through a virtual interface to another instance leaves the loop unrolled
  initial begin
    virtual ifc v2;
    logic [30:0] sum;
    #4;
    v2 = i2;
    sum = 0;
    for (int k = 0; k < 3; ++k) begin
      i1.a = 1;
      v2.a = 5;
      sum += i1.a;
    end
    `checkh(sum, 31'h3);
    `checkh(i2.a, 31'h5);
  end

  initial begin
    Cls c;
    #5;
    c = new;
    `checkh(c.run(c), 31'hf);
  end

  initial begin
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
