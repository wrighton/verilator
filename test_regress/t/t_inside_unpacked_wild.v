// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// X and Z bits of an element of a constant array match any value bit, as with '==?'
// (IEEE 1800-2023 11.4.6, 11.4.13): an element extends with sign only if the value is signed
// too, so an X or Z sign bit extends as such, and an unsigned element with zeros
module t;
  // verilator lint_off WIDTH
  localparam logic [3:0] W4[2] = '{4'b10z1, 4'b0110};
  localparam logic signed [2:0] SW3[1] = '{3'bx01};
  localparam logic [2:0] UW3[1] = '{3'bxz1};
  localparam logic [2:0] UZ3[1] = '{3'bzx1};
  localparam logic [1:0] UW2[3] = '{default: 2'b00, 0: 2'bx1};
  localparam bit C_HIT = 4'b1011 inside {W4};
  localparam bit C_MISS = 4'b1100 inside {W4};
  localparam bit C_UMISS = 4'shf inside {UW3};
  localparam bit C_UHIT = 4'sh7 inside {UW3};
  localparam bit C_SHIT = 4'sb1101 inside {SW3};
  localparam bit C_DMISS = 8'sd43 inside {UW2};

  logic [3:0] l4;
  logic signed [3:0] ls4;
  bit signed [3:0] bs4;
  bit signed [7:0] bs8;
  int r;

  if (4'shf inside {UW3}) begin : g_umiss
    localparam bit FOUND = 1;
  end else begin : g_umiss
    localparam bit FOUND = 0;
  end
  // verilator lint_on WIDTH

  initial begin
    `checkh(C_HIT, 1'b1);
    `checkh(C_MISS, 1'b0);
    `checkh(C_UMISS, 1'b0);
    `checkh(C_UHIT, 1'b1);
    `checkh(C_SHIT, 1'b1);
    `checkh(C_DMISS, 1'b0);
    `checkh(g_umiss.FOUND, 1'b0);
    // verilator lint_off WIDTH
    l4 = 4'b1011;
    `checkh(l4 inside {W4}, 1'b1);
    l4 = 4'b1001;
    `checkh(l4 inside {W4}, 1'b1);
    l4 = 4'b0011;
    `checkh(l4 inside {W4}, 1'b0);
    ls4 = 4'sb1101;
    `checkh(ls4 inside {SW3}, 1'b1);
    ls4 = 4'sb1110;
    `checkh(ls4 inside {SW3}, 1'b0);
    bs4 = 4'shf;
    `checkh(bs4 inside {UW3}, 1'b0);
    `checkh(bs4 inside {UZ3}, 1'b0);
    bs4 = 4'sh7;
    `checkh(bs4 inside {UW3}, 1'b1);
    `checkh(bs4 inside {UZ3}, 1'b1);
    bs8 = 8'sd43;
    `checkh(bs8 inside {UW2}, 1'b0);
    bs8 = 8'sd3;
    `checkh(bs8 inside {UW2}, 1'b1);
    bs8 = 8'sd0;
    `checkh(bs8 inside {UW2}, 1'b1);
    // As a case item
    case (1'b1)
      (4'sb1101 inside {SW3}): r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    l4 = 4'b1001;
    case (1'b1)
      (l4 inside {W4}): r = 1;
      default: r = 0;
    endcase
    `checkh(r, 1);
    // verilator lint_on WIDTH
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
