// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each variable is only used by a method of Writer, and by a function that calls just that method
package Pkg;
  int number;
  int numbers[4];
  bit [7:0] bits;
  int queue[$];
  int by_virtual;
  int by_interface;
  int by_randomize;
  int by_sample;
  function int set_by_sample();
    by_sample = 5;
    return 1;
  endfunction
endpackage

interface class Setter;
  pure virtual function void set_interface(int value);
endclass

class Writer implements Setter;
  rand bit [3:0] random;
  function void set(int value);
    Pkg::number = value;
  endfunction
  function void set_element(int value);
    Pkg::numbers[2] = value;
  endfunction
  function void set_bit();
    Pkg::bits[3] = 1'b1;
  endfunction
  function void remove();
    Pkg::queue.delete(1);
  endfunction
  virtual function void set_virtual(int value);
  endfunction
  virtual function void set_interface(int value);
    Pkg::by_interface = value;
  endfunction
  function void post_randomize();
    Pkg::by_randomize = 5;
  endfunction
endclass

class Derived extends Writer;
  virtual function void set_virtual(int value);
    Pkg::by_virtual = value;
  endfunction
endclass

class Caller;
  int zeros[4];
  function void call(Writer writer, Writer derived, Setter setter);
    call_set(writer);
    call_others(writer, derived, setter);
  endfunction
  function void call_set(Writer writer);
    Pkg::number = 1;
    writer.set(5);
    `checkd(Pkg::number, 5);
  endfunction
  function void call_others(Writer writer, Writer derived, Setter setter);
    Pkg::numbers = zeros;
    writer.set_element(5);
    `checkd(Pkg::numbers[2], 5);
    Pkg::bits = 8'h01;
    writer.set_bit();
    `checkd(Pkg::bits, 8'h09);
    Pkg::queue = {1, 2, 3};
    writer.remove();
    `checkd(Pkg::queue.size(), 2);
    Pkg::by_virtual = 1;
    derived.set_virtual(5);
    `checkd(Pkg::by_virtual, 5);
    Pkg::by_interface = 1;
    setter.set_interface(5);
    `checkd(Pkg::by_interface, 5);
    Pkg::by_randomize = 1;
    void'(writer.randomize());
    `checkd(Pkg::by_randomize, 5);
  endfunction
endclass

module t (
    input clk
);
  int cyc;
  int from_clocked;
  int from_comb;

  // Writes variables of the module
  class ModuleWriter;
    function void set_clocked(int value);
      from_clocked = value;
    endfunction
    function void set_comb(int value);
      from_comb = value;
    endfunction
  endclass

  covergroup Cov;
    coverpoint Pkg::set_by_sample();
  endgroup

  Writer writer = new;
  Derived derived = new;
  Caller caller = new;
  ModuleWriter module_writer = new;
  Cov cov = new;
  int comb_number;

  always_comb begin
    from_comb = 1;
    module_writer.set_comb(cyc);
    comb_number = from_comb;
  end

  always @(posedge clk) begin
    from_clocked = 1;
    module_writer.set_clocked(cyc);
    `checkd(from_clocked, cyc);
  end

  always @(posedge clk) begin
    Pkg::by_sample = 1;
    cov.sample();
    `checkd(Pkg::by_sample, 5);
  end

  always @(posedge clk) begin
    `checkd(comb_number, cyc);
    caller.call(writer, derived, writer);
    cyc <= cyc + 1;
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
