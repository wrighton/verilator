// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables a nonblocking assignment writes in a function combinational logic may call, which is
// executed as a blocking one, also written by a blocking assignment in an 'always @(...)', and by
// a nonblocking assignment in clocked logic, so reported as BLKANDNBLK, as before

class C;
  static logic [7:0] s;
  static function void f(logic b);
    s <= b ? 8'h09 : 8'h01;
  endfunction
endclass

module t (
    input clk,
    input logic [7:0] a,
    input logic b,
    output logic [31:0] o
);

  // A static function of a class, from 'always_comb'
  always @(a) C::s = a;
  always_comb C::f(b);
  always @(posedge clk) C::s <= 8'h05;

  // An override of a virtual function, from 'always @*'
  logic [7:0] v;
  class VBase;
    virtual function void put(logic d);
    endfunction
  endclass
  class VDrv extends VBase;
    virtual function void put(logic d);
      v <= {8{d}};
    endfunction
  endclass
  VBase v_o;
  initial begin
    VDrv v_d;
    v_d = new;
    v_o = v_d;
  end
  always @* v_o.put(b);
  always @(a) v = a;
  always @(posedge clk) v <= 8'h05;

  // A function exported to a context DPI import, from 'always_comb'
  logic [7:0] e;
  export "DPI-C" function set_e;
  import "DPI-C" context function void call_set_e(input bit d);
  function void set_e(input bit d);
    e <= {8{d}};
  endfunction
  always_comb call_set_e(b);
  always @(a) e = a;
  always @(posedge clk) e <= 8'h05;

  // A function a method calls, from 'always_comb'
  logic [7:0] m;
  class MDrv;
    function void put(logic d);
      put2(d);
    endfunction
    function void put2(logic d);
      m <= {8{d}};
    endfunction
  endclass
  MDrv m_o;
  initial m_o = new;
  always_comb m_o.put(b);
  always @(a) m = a;
  always @(posedge clk) m <= 8'h05;

  assign o = {C::s, v, e, m};

endmodule
