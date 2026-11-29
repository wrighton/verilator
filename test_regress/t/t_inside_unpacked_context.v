// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A value 'inside' an unpacked array is compared with each element as by '==?', so the
// operators of a narrower value are sized by the elements (IEEE 1800-2023 11.4.13, 11.6.1)
module t;
  localparam bit [5:0] EIGHT_P[1] = '{6'd8};
  localparam bit signed [5:0] NEG_P[2] = '{-6'sd8, 6'sd3};
  bit [5:0] arr[2];
  int calls;
  function automatic bit [2:0] seven();
    ++calls;
    return 3'd7;
  endfunction

  // verilator lint_off WIDTH
  localparam bit C_EIGHT = (3'd7 + 3'd1) inside {EIGHT_P};
  localparam bit C_NEG = (3'sb100 + 3'sb100) inside {NEG_P};
  if ((3'd7 + 3'd1) inside {EIGHT_P}) begin : g_eight
    localparam bit FOUND = 1;
  end else begin : g_eight
    localparam bit FOUND = 0;
  end
  // verilator lint_on WIDTH

  bit [2:0] v;
  bit signed [2:0] s;

  initial begin
    `checkh(C_EIGHT, 1'b1);
    `checkh(C_NEG, 1'b1);
    `checkh(g_eight.FOUND, 1'b1);
    v = 3'd7;
    s = -3'sd4;
    arr[0] = 6'd1;
    arr[1] = 6'd14;
    // verilator lint_off WIDTH
    `checkh((v + 3'd1) inside {EIGHT_P}, 1'b1);
    `checkh((v + 3'd1) inside {arr}, 1'b0);
    `checkh((v + 3'd7) inside {arr}, 1'b1);
    `checkh((seven() + 3'd1) inside {EIGHT_P}, 1'b1);
    `checkh(calls, 1);
    `checkh((s + s) inside {NEG_P}, 1'b1);
    `checkh((s - 3'sd1) inside {NEG_P}, 1'b0);
    // verilator lint_on WIDTH
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
