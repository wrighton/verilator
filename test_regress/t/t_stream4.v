// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2021 Adrien Le Masle
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);

  integer cyc;
  initial cyc = 1;

  logic [63:0] din;
  logic [63:0] dout;

  always_comb begin
    dout = {<<8{din}};
  end

  // A slice wider than the operand, also of 2**31 bits or more, takes all of it
  // (IEEE 1800-2023 11.4.14.2)
  logic [7:0] dout8;
  logic [63:0] dout64;
  logic [99:0] dout100;
  always_comb begin
    dout8 = {<<32'h8000_0000{din[15:8]}};
    dout64 = {<<32'hffff_ffff{din}};
    dout100 = {<<32'h8000_0000{din[35:0], din}};
  end

  always @(posedge clk) begin
    if (cyc != 0) begin
      cyc <= cyc + 1;

      if (cyc == 1) begin
        din <= 64'h1122334455667788;
      end

      if (cyc == 2) begin
        if (dout != 64'h8877665544332211) $stop;
        if (dout8 != 8'h77) $stop;
        if (dout64 != 64'h1122334455667788) $stop;
        if (dout100 != {36'h455667788, 64'h1122334455667788}) $stop;
      end

      if (cyc == 3) begin
        $write("*-* All Finished *-*\n");
        $finish;
      end
    end
  end

endmodule
