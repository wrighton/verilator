// DESCRIPTION: Verilator: Verilog Test module
//
// A hierarchical write to an unconnected inout port of a submodule (issue #5318)
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// verilator lint_off MULTIDRIVEN

module sub_inout (
    inout wire io
);
  initial begin
    #1;
    `checkh(io, 1'b1);
  end
endmodule

// A net of a module also written through one path by two instances of another module
module shared_leaf (
    input le
);
  wire q;
  assign q = le ? 1'b0 : 1'bz;
endmodule

module shared_writer (
    input we
);
  assign t.u_shared.q = we ? 1'b1 : 1'bz;
endmodule

// A net of a module driven there and across hierarchy, also connected to a port of an instance
module pin_reader (
    input wire i
);
endmodule

module pin_leaf (
    input le
);
  wire q;
  assign q = le ? 1'b0 : 1'bz;
  pin_reader r (q);
endmodule

// Nets of instances of a module also written each by another module, a parameterization of one
module param_leaf (
    input le
);
  wire q;
  assign q = le ? 1'b0 : 1'bz;
endmodule

module param_writer #(
    parameter int I = 0
) (
    input we
);
  assign t.g_param[I].u.q = we ? 1'b1 : 1'bz;
endmodule

// A net of a module also written through one path by a module of one instance in each of two
// instances of another, and by an interface of two instances
module inst_leaf (
    input le
);
  wire q;
  assign q = le ? 1'b0 : 1'bz;
endmodule

module inst_writer (
    input we
);
  assign t.u_inst.q = we ? 1'b1 : 1'bz;
endmodule

module inst_parent (
    input we
);
  inst_writer w (we);
endmodule

module iface_leaf (
    input le
);
  wire q;
  assign q = le ? 1'b0 : 1'bz;
endmodule

interface iface_writer (
    input we
);
  assign t.u_ifl.q = we ? 1'b1 : 1'bz;
endinterface

// A port of a module written there and across hierarchy, and a net only written across
// hierarchy
module port_leaf (
    input le,
    inout wire p
);
  assign p = le ? 1'b0 : 1'bz;
endmodule

// A variable of a module written there and across hierarchy, as only a net may be
module var_leaf (
    input le
);
  logic v;
  assign v = le ? 1'b0 : 1'bz;
endmodule

// Nets of instances of a module, each written through an instance of its own by another module
module rel_leaf (
    input le
);
  wire q;
  assign q = le ? 1'b0 : 1'bz;
endmodule

module rel_writer_a (
    input we
);
  rel_leaf u (1'b0);
  assign u.q = we ? 1'b1 : 1'bz;
endmodule

module rel_writer_b (
    input we
);
  rel_leaf u (1'b0);
  assign u.q = we ? 1'b1 : 1'bz;
endmodule

module xonly_leaf;
  wire q;
endmodule

module t;
  inst_leaf u_inst (1'b0);
  inst_parent u_ip1 (1'b0);
  inst_parent u_ip2 (1'b0);
  iface_leaf u_ifl (1'b0);
  iface_writer u_ifw1 (1'b0);
  iface_writer u_ifw2 (1'b0);
  wire port_n;
  port_leaf u_port (
      1'b0,
      port_n
  );
  logic port_e = 1'b0;
  assign u_port.p = port_e ? 1'b1 : 1'bz;
  var_leaf u_var (1'b0);
  logic var_e = 1'b0;
  assign u_var.v = var_e ? 1'b1 : 1'bz;
  rel_writer_a u_rel_a (1'b0);
  rel_writer_b u_rel_b (1'b0);
  xonly_leaf u_xonly ();
  logic xonly_a = 1'b0;
  logic xonly_b = 1'b0;
  assign u_xonly.q = xonly_a ? 1'b1 : 1'bz;
  assign u_xonly.q = xonly_b ? 1'b0 : 1'bz;
  for (genvar i = 0; i < 2; ++i) begin : g_param
    param_leaf u (1'b0);
    param_writer #(.I(i)) w (1'b0);
  end
  pin_leaf u_pin (1'b0);
  logic pin_e = 1'b0;
  assign u_pin.q = pin_e ? 1'b1 : 1'bz;
  shared_leaf u_shared (1'b0);
  shared_writer u_sw1 (1'b0);
  shared_writer u_sw2 (1'b0);
  // verilator lint_off PINMISSING
  sub_inout u_inout ();
  // verilator lint_on PINMISSING
  assign u_inout.io = 1'b1;

  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
