// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A specialization of a package class with a struct parameter, whose class registers itself by
// a package-qualified typedef, qualified by its package in a class extending a mixin class
package lib;
  class component;
  endclass

  class registry #(
      type T = int
  );
    static function T create();
      T obj = new;
      return obj;
    endfunction
  endclass

  class object_base;
  endclass
endpackage

package fb;
  import lib::*;
  virtual class component_base #(
      type BASE = component
  ) extends BASE;
  endclass

  class item extends lib::object_base;
  endclass
endpackage

package r;
  typedef struct packed {
    bit [15:0] AW;
    bit [15:0] DW;
  } params_t;
  parameter params_t DEF = '{AW: 32, DW: 64};

  class item_c #(
      parameter params_t P = DEF
  ) extends fb::item;
    typedef lib::registry#(r::item_c #(P)) type_id;
    logic [P.DW-1:0] data;
  endclass
endpackage

class chk_c extends fb::component_base;
  typedef r::item_c#(r::DEF) item_t;
  item_t it;
endclass

module t;
  initial begin
    automatic chk_c c = new;
    c.it = chk_c::item_t::type_id::create();
    `checkd($bits(c.it.data), 64);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
