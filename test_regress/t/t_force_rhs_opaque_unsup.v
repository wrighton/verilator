// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module opaque_forcer;
  import "DPI-C" function logic unrepresented_value();
  initial begin
    #2 force t.n = unrepresented_value();
  end
endmodule

module t;
  logic enabled = 1;
  wire n;
  assign n = enabled ? 1'b1 : 1'bz;
  opaque_forcer u ();
  initial begin
    #1 force n = 1'bz;
    #4 enabled = 0;
  end

  wire [6:0] source;
  assign source = enabled ? 7'h11 : 7'bz;
  wire selected;
  assign selected = enabled ? 1'b1 : 1'bz;
  int count = 0;
  function automatic int next_index();
    count = count + 1;
    return count % 7;
  endfunction
  initial #1 force selected = source[next_index()];
  initial #1 force selected = source[$urandom&1];
  function automatic int random_index();
    random_index = $urandom & 1;
  endfunction
  function automatic int nested_random_index();
    return random_index();
  endfunction
  initial #1 force selected = source[random_index()];
  initial #1 force selected = source[nested_random_index()];
  // A selector index calling a function or method is unsupported
  function automatic int mirrored_index(int position);
    return 6 - position;
  endfunction
  int position = 1;
  initial #1 force selected = source[mirrored_index(position)];
  import "DPI-C" pure function int dpi_index(input int position);
  initial #1 force selected = source[dpi_index(position)];
  class Base;
    virtual function int pick();
      return 0;
    endfunction
  endclass
  class Derived extends Base;
    virtual function int pick();
      return $urandom & 1;
    endfunction
  endclass
  Base handle;
  initial begin
    Derived derived;
    derived = new;
    handle = derived;
    #1 force selected = source[handle.pick()];
  end

  function automatic void set_z(output logic value);
    value = 1'bz;
  endfunction
  function automatic logic indirect_value();
    indirect_value = 1'b1;
    set_z(indirect_value);
  endfunction
  wire indirect;
  assign indirect = enabled ? 1'b1 : 1'bz;
  initial #1 force indirect = indirect_value();
endmodule
