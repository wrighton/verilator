// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Yutetsu TAKATSUKASA
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Test to check whether the following spec is properly implemented.
// In IEEE 1800-2023 7.4.1 Packed arrays:
//   If a packed array is declared as signed, then the array viewed as a single
//   vector shall be signed. The individual elements of the array are unsigned
//   unless they are of a named type declared as signed.

module t;
  typedef logic signed [2:0] named_t;
  typedef named_t [1:0] named_named_t;
  typedef logic signed [1:0][2:0] named_unnamed_t;

  named_named_t [1:0] named_named;
  named_t [1:0][1:0] named_2d;
  named_unnamed_t [1:0] named_unnamed;
  logic signed [1:0][1:0][2:0] unnamed;

  initial begin
    logic signed [11:0] whole_result;
    logic signed [5:0] slice_result;
    logic signed [2:0] element_result;

    // Set 1 to MSB(=sign bit)
    named_named = 12'b100000_000000;
    named_2d = 12'b100000_000000;
    named_unnamed = 12'b100000_000000;
    unnamed = 12'b100000_000000;

    whole_result = $signed((named_named >>> 1) >> 11);
    `checkd(whole_result, 0);
    slice_result = $signed((named_named[1] >>> 1) >> 5);
    `checkd(slice_result, 0);
    element_result = $signed((named_named[1][1] >>> 1) >> 2);
    `checkd(element_result, 1);

    whole_result = $signed((named_2d >>> 1) >> 11);
    `checkd(whole_result, 0);
    element_result = $signed((named_2d[1][1] >>> 1) >> 2);
    `checkd(element_result, 1);

    whole_result = $signed((named_unnamed >>> 1) >> 11);
    `checkd(whole_result, 0);
    slice_result = $signed((named_unnamed[1] >>> 1) >> 5);
    `checkd(slice_result, 1);
    element_result = $signed((named_unnamed[1][1] >>> 1) >> 2);
    `checkd(element_result, 0);

    whole_result = $signed((unnamed >>> 1) >> 11);
    `checkd(whole_result, 1);
    slice_result = $signed((unnamed[1] >>> 1) >> 5);
    `checkd(slice_result, 0);
    element_result = $signed((unnamed[1][1] >>> 1) >> 2);
    `checkd(element_result, 0);
    // A part-select is unsigned even when it selects the whole array (IEEE 1800-2023 11.8.1)
    whole_result = $signed((unnamed[1:0] >>> 1) >> 11);
    `checkd(whole_result, 0);
    slice_result = $signed((named_unnamed[1][1:0] >>> 1) >> 5);
    `checkd(slice_result, 0);

    // Whole-array part-selects are zero-extended and shift logically
    begin
      logic signed [4:2][4:0] desc;
      // verilator lint_off ASCRANGE
      logic signed [2:4][4:0] asc;
      // verilator lint_on ASCRANGE
      logic [14:0] raw;
      logic [16:0] wide;
      logic [14:0] shifted;
      raw = 15'h4201;
      for (int i = 0; i < 8; ++i) begin
        desc = raw;
        asc = raw;
        // verilator lint_off WIDTHEXPAND
        wide = desc;
        `checkh(wide, {{2{raw[14]}}, raw});
        wide = desc[4:2];
        `checkh(wide, {2'b0, raw});
        wide = asc[2:4];
        `checkh(wide, {2'b0, raw});
        // verilator lint_on WIDTHEXPAND
        shifted = desc >>> 1;
        `checkh(shifted, {raw[14], raw[14:1]});
        shifted = desc[4:2] >>> 1;
        `checkh(shifted, {1'b0, raw[14:1]});
        shifted = asc[2:4] >>> 1;
        `checkh(shifted, {1'b0, raw[14:1]});
        raw = raw * 15'd5 + 15'h2f3b;
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
