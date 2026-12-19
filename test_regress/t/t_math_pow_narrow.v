// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

// A signed power with a negative exponent is 0 unless the base is 0, 1 or -1
// (IEEE 1800-2023 Table 11-4). The base is context determined, so assigned to
// a narrower variable it keeps the width of the expression, and is -1 only if
// all of its bits are set, not only those that fit the variable (11.6.1, 11.8.2).

module t (
    input clk
);

  int cyc = 0;

  bit signed [31:0] b32;
  bit signed [63:0] b64;
  bit signed [31:0] e32;
  bit signed [63:0] e64;
  bit signed [99:0] e100;

  task automatic check(input bit [14:0] exp15, input bit [39:0] exp40, input int expu);
    bit [14:0] r15;
    bit [39:0] r40;
    r15 = 15'(b32 ** e32);
    `checkh(r15, exp15);
    r15 = 15'(b32 ** e64);
    `checkh(r15, exp15);
    r40 = 40'(b64 ** e64);
    `checkh(r40, exp40);
    r40 = 40'(b64 ** e100);
    `checkh(r40, exp40);
    // verilator lint_off WIDTHTRUNC
    r15 = b32 ** e32;
    `checkh(r15, exp15);
    r40 = b64 ** e64;
    `checkh(r40, exp40);
    // verilator lint_on WIDTHTRUNC
    // In an unsigned context the base is unsigned, so not -1
    r15 = 15'((b32 ** e32) + 32'd1);
    `checkh(r15, 15'(expu));
    r40 = 40'((b64 ** e64) + 64'd1);
    `checkh(r40, 40'(expu));
  endtask

  // Operands set in one cycle are checked in the next
  always @(posedge clk) begin
    cyc <= cyc + 1;
    case (cyc)
      0: begin
        b32 <= -1;
        b64 <= -1;
        e32 <= -2;
        e64 <= -2;
        e100 <= -2;
      end
      1: begin
        check(15'h1, 40'h1, 1);
        e32 <= -1;
        e64 <= -1;
        e100 <= -1;
      end
      2: begin
        check('1, '1, 1);
        // All the bits that fit the result are set, but the base is positive
        b32 <= 32'h7fff;
        b64 <= 64'hff_ffff_ffff;
      end
      3: begin
        check(15'h0, 40'h0, 1);
        b32 <= 1;
        b64 <= 1;
      end
      4: begin
        check(15'h1, 40'h1, 2);
        b32 <= -1;
        b64 <= -1;
        e32 <= 3;
        e64 <= 3;
        e100 <= 3;
      end
      5: begin
        check('1, '1, 0);
      end
      6: begin
        $write("*-* All Finished *-*\n");
        $finish;
      end
      default: ;
    endcase
  end
endmodule
