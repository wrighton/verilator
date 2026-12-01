// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2022 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc = 0;
  wire [6:0] a = cyc[6:0];
  wire s = cyc[0];

  // Operators on non-tristate signals never produce z
  wire and_z = 1'bz === (a[0] & a[1]);
  wire redxor_z = (^a === 1'bz);
  wire redand_nz = (&a !== 1'bz);
  wire not_z = (~a === 7'bz);
  wire add_z = ((a + 7'd1) === 7'b000000z);
  wire add_nz = ((a + 7'd1) !== 7'b000000z);
  wire concat_z = ({a, a} === 14'bz);
  wire concat_nz = ({a, a} !== 14'bz);
  wire cond_z = ((s ? a : 7'd0) === 7'bz);
  wire var_z = ({cyc[1:0], cyc[1:0]} === 4'bz);

  // Operators on a tristate net give x, never z, for its z
  wire n = s ? 1'b1 : 1'bz;
  wire and_one = n & 1'b1;
  wire or_zero = n | 1'b0;
  wire and_self = n & n;
  wire [1:0] concat_and = {n, n & 1'b1};
  wire [3:0] n4 = s ? 4'b1010 : 4'bz;
  wire [3:0] not_not = ~(~n4);
  wire [3:0] mul_one = n4 * 4'h1;
  wire [3:0] div_one = n4 / 4'h1;
  wire redand_one = &n;
  wire redor_one = |n;
  wire redxor_one = ^n;
  wire lognot_lognot = !(!n);
  // A condition still gives its z
  wire cond_and = s ? 1'bz : 1'b0;
  wire cond_or = s ? 1'bz : 1'b1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    `checkh(and_z, 1'b0);
    `checkh(redxor_z, 1'b0);
    `checkh(redand_nz, 1'b1);
    `checkh(not_z, 1'b0);
    `checkh(add_z, 1'b0);
    `checkh(add_nz, 1'b1);
    `checkh(concat_z, 1'b0);
    `checkh(concat_nz, 1'b1);
    `checkh(cond_z, 1'b0);
    `checkh(var_z, 1'b0);
    `checkh((a[2:0] | 3'd1) === 3'bzz1, 1'b0);
    `checkh(and_one === 1'bz, 1'b0);
    `checkh(or_zero === 1'bz, 1'b0);
    `checkh(and_self === 1'bz, 1'b0);
    `checkh(concat_and[0] === 1'bz, 1'b0);
    `checkh(not_not === 4'bz, 1'b0);
    `checkh(mul_one === 4'bz, 1'b0);
    `checkh(div_one === 4'bz, 1'b0);
    `checkh(redand_one === 1'bz, 1'b0);
    `checkh(redor_one === 1'bz, 1'b0);
    `checkh(redxor_one === 1'bz, 1'b0);
    `checkh(lognot_lognot === 1'bz, 1'b0);
    `checkh(cond_and === 1'bz, s);
    `checkh(cond_or === 1'bz, s);
    if (s) begin
      `checkh(and_one, 1'b1);
      `checkh(or_zero, 1'b1);
      `checkh(concat_and, 2'b11);
      `checkh(not_not, 4'b1010);
      `checkh(mul_one, 4'b1010);
      `checkh(redor_one, 1'b1);
    end else begin
      `checkh(cond_or, 1'b1);
    end
    if (cyc == 9) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
