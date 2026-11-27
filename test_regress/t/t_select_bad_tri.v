// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2008 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;

  reg [72:1] in;
  int ua[8];
  int ur[2];
  initial begin
    if (in[((1'h0/1'b0))+:71] != 71'h0) $stop;
    // Also of an unpacked array
    ur = ua[3'b0x1+:2];
    ur = ua[3'b0z1-:2];
    ua[3'bx01+:2] = ur;
  end

endmodule
