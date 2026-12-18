// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of one interface's port, the ports of the others, and nets they feed, keep the
// high impedance they have

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%b exp=%b (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

interface ifc (
    inout wire [3:0] p
);
endinterface

module reader (
    ifc x
);
  wire [3:0] y;
  assign y = x.p;
endmodule

module t;
  wire [3:0] forced;
  wire [3:0] undriven;
  wire [3:0] partly;
  wire [3:0] zero;
  wire [3:0] later;  // Only a force gives it a value
  wire [3:0] copy;
  logic part = 1;
  logic [3:0] none = 4'h0;
  logic [3:0] value = 4'ha;
  int matched;

  ifc i_forced (.p(forced));
  ifc i_undriven (.p(undriven));
  ifc i_partly (.p(partly));
  ifc i_zero (.p(zero));
  ifc i_later (.p(later));
  reader r_later (.x(i_later));
  reader r_undriven (.x(i_undriven));

  assign partly[1:0] = {part, 1'b0};
  assign zero = none;
  assign copy = i_undriven.p;

  task check_others();
    `checkb(i_undriven.p, 4'bzzzz);
    `checkb(r_undriven.y, 4'bzzzz);
    `checkb(copy, 4'bzzzz);
    if (part) `checkb(i_partly.p, 4'bzz10);
    if (!part) `checkb(i_partly.p, 4'bzz00);
    `checkb(i_zero.p === 4'bzzzz, 1'b0);
    `checkb(i_zero.p, 4'h0);
    // Z does not compare equal to zero
    `checkb(r_undriven.y === 4'h0, 1'b0);
    `checkb(copy === 4'h0, 1'b0);
  endtask

  initial begin
    #1;
    check_others();
    force i_forced.p = 4'h5;
    #1;
    `checkb(forced, 4'h5);
    check_others();
    matched = 0;
    case (r_later.y)
      4'h0: matched = 1;
      4'bzzzz: matched = 2;
      default: matched = 3;
    endcase
    `checkb(matched, 2);
    force later = value;
    #1;
    `checkb(r_later.y, 4'ha);
    `checkb(i_later.p, 4'ha);
    release later;
    release i_forced.p;
    #1;
    `checkb(r_later.y, 4'bzzzz);
    `checkb(forced, 4'bzzzz);
    part = 0;
    #1;
    check_others();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
