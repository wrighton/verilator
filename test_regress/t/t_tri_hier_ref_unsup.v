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

module t;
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
