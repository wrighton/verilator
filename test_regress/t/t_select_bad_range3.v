// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2015 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t (  /*AUTOARG*/
    // Outputs
    outwires,
    // Inputs
    inwires
);

  input [7:0] inwires[12:10];
  output wire [7:0] outwires[12:10];

  assign outwires[10] = inwires[11];
  assign outwires[11] = inwires[12];
  assign outwires[12] = inwires[13];  // must be an error here
  wire [7:0] lsb0[4];
  wire signed [1:0] s2 = 0;
  wire [7:0] s2_index = lsb0[s2];  // no width warning, as the index fits
  wire [7:0] cast_index = lsb0[3'(s2)];  // width warning on the 3-bit index
  wire [7:0] negl[-2:5];
  wire [7:0] high[1:8];
  wire [7:0] u8 = 0;
  wire signed [1:0] i2 = 0;
  wire [7:0] negl_u8 = negl[u8];  // no width warning on an offset index
  wire [7:0] high_i2 = high[i2];  // no width warning on an offset index

endmodule
