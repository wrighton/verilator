// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A force of an inout port of one interface leaves the rest of the design as it is: other
// interfaces not joined to it, and other instances of the same interface

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface bus_ifc (
    inout wire [7:0] p,
    input bit clk
);
  logic [7:0] data = 0;
  logic oe = 0;
  logic seen = 0;
  assign p = oe ? data : 'z;
  clocking cb @(posedge clk);
    output seen;
  endclocking
endinterface

class Driver;
  virtual bus_ifc vif;
  task drive(logic [7:0] value);
    vif.data = value;
    vif.oe = 1;
    vif.cb.seen <= 1;
  endtask
endclass

module agent (
    bus_ifc b
);
  initial begin
    #3;
    b.data = 8'h21;
    b.oe = 1;
  end
endmodule

// Uses that a forced port's high impedance does not follow
interface other_ifc (
    inout wire [7:0] q
);
  wire [7:0] first;
  wire [7:0] second;
  assign first = q;
  assign second = first;
  function bit is_value(input logic [7:0] value);
    case (q)
      value: return 1;
      default: return 0;
    endcase
  endfunction
endinterface

module pass (
    input wire [3:0] a,
    output wire [3:0] o
);
  assign o = a;
endmodule

module other_reader (
    other_ifc x
);
  wire [7:0] y;
  assign y = x.q;
endmodule

// Two of one type inside an interface: one copies its port, and one is driven by an output of a
// module and has a force
interface inner_ifc;
  // Those are different instances
  // verilator lint_off MULTIDRIVEN
  wire [3:0] p;
  // verilator lint_on MULTIDRIVEN
endinterface

interface outer_ifc (
    inout wire [3:0] x
);
  inner_ifc a ();
  inner_ifc b ();
  assign b.p = x;
  bit on = 0;
  always @(on) begin
    if (on) force a.p = 4'h3;
    else release a.p;
  end
endinterface

module t;
  bit clk = 0;
  always #5 clk = ~clk;

  wire [7:0] n_forced;
  wire [7:0] n_unforced;
  wire [7:0] n_class;
  bus_ifc forced (
      .p(n_forced),
      .clk
  );
  bus_ifc unforced (
      .p(n_unforced),
      .clk
  );
  bus_ifc by_class (
      .p(n_class),
      .clk
  );
  agent u_agent (.b(unforced));
  Driver driver;

  wire [7:0] o;
  logic [7:0] o_data = 8'h5a;
  logic o_oe = 1;
  assign o = o_oe ? o_data : 'z;
  other_ifc other (.q(o));
  other_ifc other_part (.q({o[3:0], o[7:4]}));
  other_reader u_reader (.x(other));
  wire [3:0] passed;
  pass u_pass (
      .a(o[3:0]),
      .o(passed)
  );
  logic [3:0] inner_data = 4'h9;
  wire [3:0] inner_net;
  assign inner_net = inner_data;
  outer_ifc outer (.x(inner_net));
  pass inner_pass (
      .a(inner_data),
      .o(outer.a.p)
  );
  wire [7:0] elements[2];
  assign elements[1] = o;

  task check_other(logic [7:0] value);
    `checkh(other.q, value);
    `checkh(other.second, value);
    `checkh(other_part.q, {value[3:0], value[7:4]});
    `checkh(u_reader.y, value);
    `checkh(passed, value[3:0]);
    `checkh(elements[1], value);
    if (!other.is_value(value)) `stop;
    case (other.q)
      o_data: ;
      default: `stop;
    endcase
  endtask

  initial begin
    driver = new;
    driver.vif = by_class;
    #1;
    check_other(8'h5a);
    `checkh(outer.b.p, 4'h9);
    `checkh(outer.a.p, 4'h9);
    `checkh(n_unforced, 8'hzz);
    forced.data = 8'h05;
    forced.oe = 1;
    #1;
    `checkh(n_forced, 8'h05);
    force forced.p = 8'hz3;
    #3;
    `checkh(forced.p, 8'hz3);
    `checkh(n_forced, 8'hz3);
    `checkh(n_unforced, 8'h21);
    `checkh(unforced.p, 8'h21);
    driver.drive(8'h77);
    o_data = 8'ha6;
    inner_data = 4'h6;
    #1;
    check_other(8'ha6);
    `checkh(outer.b.p, 4'h6);
    `checkh(outer.a.p, 4'h6);
    `checkh(n_class, 8'h77);
    `checkh(by_class.p, 8'h77);
    by_class.oe = 0;
    #1;
    `checkh(n_class, 8'hzz);
    `checkh(by_class.p, 8'hzz);
    release forced.p;
    #1;
    `checkh(forced.p, 8'h05);
    `checkh(n_unforced, 8'h21);
    check_other(8'ha6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
