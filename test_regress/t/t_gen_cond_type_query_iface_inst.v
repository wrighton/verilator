// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A type query in a generate condition of a member of an interface instance reads the
// declaration of the instance's specialization, not of the interface with its defaults
// (IEEE 1800-2023 20.6.2, 27.5): an instance here, nested in one, an element of an instance
// array, or connected to an interface or modport port of an instance

interface bus #(
    parameter int W = 4
) ();
  logic [W-1:0] d;
  modport mp(input d);
endinterface

interface outer #(
    parameter int W = 4
) ();
  bus #(.W(W + 1)) inner ();
endinterface

interface plain ();
  logic [6:0] d;
endinterface

module port_leaf (
    bus b
);
  if ($bits(b.d) == 10) begin : g_port
    localparam int OK = 1;
  end else begin : g_port
    localparam int OK = 0;
  end
endmodule

module mp_leaf (
    bus.mp b
);
endmodule

module dflt_leaf (
    bus b
);
endmodule

module t;
  bus #(.W(9)) b9 ();
  bus #(.W(10)) b10 ();
  bus #(.W(13)) b13 ();
  bus bdef ();
  outer #(.W(11)) o ();
  bus #(.W(12)) ba[2] ();
  plain p ();

  port_leaf l10 (.b(b10));
  mp_leaf lm (.b(b13));
  dflt_leaf ld (.b(bdef));

  // An interface instance of this module
  if ($bits(b9.d) == 9) begin : g_inst
    localparam int OK = 1;
  end else begin : g_inst
    localparam int OK = 0;
  end
  // Other queries of it
  if ($size(b9.d) == 9 && $left(b9.d) == 8 && $right(b9.d) == 0) begin : g_dims
    localparam int OK = 1;
  end else begin : g_dims
    localparam int OK = 0;
  end
  if ($bits(type(b9.d)) == 9) begin : g_type
    localparam int OK = 1;
  end else begin : g_type
    localparam int OK = 0;
  end
  // Nested in one
  if ($bits(o.inner.d) == 12) begin : g_nested
    localparam int OK = 1;
  end else begin : g_nested
    localparam int OK = 0;
  end
  // An element of an instance array
  if ($bits(ba[1].d) == 12) begin : g_elem
    localparam int OK = 1;
  end else begin : g_elem
    localparam int OK = 0;
  end
  // Through an interface port of an instance, and a modport port
  if ($bits(l10.b.d) == 10) begin : g_port
    localparam int OK = 1;
  end else begin : g_port
    localparam int OK = 0;
  end
  if ($bits(lm.b.d) == 13) begin : g_modport
    localparam int OK = 1;
  end else begin : g_modport
    localparam int OK = 0;
  end
  // Through a port connected to an interface with its defaults
  if ($bits(ld.b.d) == 4) begin : g_dflt
    localparam int OK = 1;
  end else begin : g_dflt
    localparam int OK = 0;
  end
  // Of an interface without parameters
  if ($bits(p.d) == 7) begin : g_plain
    localparam int OK = 1;
  end else begin : g_plain
    localparam int OK = 0;
  end
  // In a parameter value and a declaration's range
  localparam int LB = $bits(b9.d);
  localparam int LP = $bits(l10.b.d);
  logic [$bits(lm.b.d)-1:0] sized;

  initial begin
    `checkd(g_inst.OK, 1);
    `checkd(g_dims.OK, 1);
    `checkd(g_type.OK, 1);
    `checkd(g_nested.OK, 1);
    `checkd(g_elem.OK, 1);
    `checkd(g_port.OK, 1);
    `checkd(g_modport.OK, 1);
    `checkd(g_dflt.OK, 1);
    `checkd(g_plain.OK, 1);
    `checkd(l10.g_port.OK, 1);
    `checkd(LB, 9);
    `checkd(LP, 10);
    `checkd($bits(sized), 13);
    // As read at run time
    `checkd($bits(b9.d), 9);
    `checkd($bits(o.inner.d), 12);
    `checkd($bits(ba[1].d), 12);
    `checkd($bits(l10.b.d), 10);
    `checkd($bits(lm.b.d), 13);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
