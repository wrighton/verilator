// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Dynamic waits whose conditions call DPI imports with context, directly or through a method,
// which call exports writing what triggers read: variables, and a member of an interface through
// a virtual interface

interface ifc;
  int data;
endinterface

module t;
  ifc i ();
  virtual ifc vif;
  int src = 0;
  int value = 0;
  int n_value = 0;
  int n_data = 0;
  bit go = 0;
  bit done = 0;
  int x = 0;
  int n_x = 0;
  bit count_done = 0;

  export "DPI-C" function dpi_write;
  function void dpi_write(int n);
    value = n;
    vif.data = n;
  endfunction
  import "DPI-C" context function int dpi_condition(int n);
  export "DPI-C" function dpi_write_x;
  function void dpi_write_x(int n);
    x = n;
  endfunction
  import "DPI-C" context function int dpi_count();

  class Counter;
    function int get();
      return dpi_count();
    endfunction
  endclass

  always @(value)++n_value;
  always @(i.data + 17)++n_data;
  always @(x + 7)++n_x;

  initial begin
    vif = i;
    // verilator lint_off SIDEEFFECT
    wait (dpi_condition(src) != 0 && go);
    // verilator lint_on SIDEEFFECT
    done = 1;
  end
  initial begin
    automatic Counter c = new;
    #1;
    // verilator lint_off SIDEEFFECT
    wait (c.get() >= 3);
    // verilator lint_on SIDEEFFECT
    count_done = 1;
  end

  initial begin
    #2 src = 1;
    #2;
    `checkd(value, 7);
    `checkd(i.data, 7);
    `checkd(n_value, 1);
    `checkd(n_data, 1);
    `checkd(done, 0);
    `checkd(x, 11);
    `checkd(n_x, 1);
    `checkd(count_done, 1);
    go = 1;
    #2;
    `checkd(done, 1);
    `checkd(n_value, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
