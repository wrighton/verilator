// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // The format is an argument, so not a constant format: folded in a constant function, formatted
  // at runtime otherwise, alike
  function automatic string fmts(string fmt, string s);
    return $sformatf(fmt, s);
  endfunction
  function automatic string fmti(string fmt, int i);
    return $sformatf(fmt, i);
  endfunction
  function automatic string fmtr(string fmt, real r);
    return $sformatf(fmt, r);
  endfunction

  localparam string F_X = fmts("%x", "ab");
  localparam string F_H = fmts("%h", "ab");
  localparam string F_HE = fmts("%H", "");
  localparam string F_0X = fmts("%0x", "ab");
  localparam string F_8H = fmts("%8h", "a");
  localparam string F_6H = fmts("%6h", "abc");
  localparam string F_LX = fmts("%-6x|", "ab");
  localparam string F_D = fmts("%d", "ab");
  localparam string F_B = fmts("%b", "a");
  localparam string F_S = fmts("%5s", "ab");
  localparam string F_P = fmts("%p", "ab");
  localparam string F_I = fmti("<%5d|>", -5);
  localparam string F_R = fmtr("%5.2f", 3.14159);

  bit never;
  string ab, a, e;

  // Unknown until runtime, so not folded
  function automatic string hide(string s);
    return never ? "?" : s;
  endfunction

  initial begin
    never = $test$plusargs("never");
    ab = hide("ab");
    a = hide("a");
    e = hide("");

    `checks(F_X, "6162");
    `checks(fmts(hide("%x"), ab), "6162");
    // %h is %x (IEEE 1800-2023 21.2.1.1)
    `checks(F_H, "6162");
    `checks(fmts(hide("%h"), ab), "6162");
    `checks($sformatf("%h", ab), "6162");
    `checks(F_HE, "0");
    `checks(fmts(hide("%H"), e), "0");
    // A zero width is the minimum width (IEEE 1800-2023 21.2.1.2)
    `checks(F_0X, "6162");
    `checks(fmts(hide("%0x"), ab), "6162");
    `checks($sformatf("%0h", ab), "6162");
    `checks(F_8H, "00000061");
    `checks(fmts(hide("%8h"), a), "00000061");
    `checks(F_6H, "616263");
    `checks(fmts(hide("%6h"), hide("abc")), "616263");
    `checks($sformatf("%6h", hide("abc")), "616263");
    // A narrower width keeps it a string
    `checks($sformatf("%3h", hide("abc")), "abc");
    `checks(F_LX, "6162  |");
    `checks(fmts(hide("%-6x|"), ab), "6162  |");
    // Other formats of a string give the string
    `checks(F_D, "ab");
    `checks(fmts(hide("%d"), ab), "ab");
    `checks(F_B, "a");
    `checks(fmts(hide("%b"), a), "a");
    `checks(F_S, "   ab");
    `checks(fmts(hide("%5s"), ab), "   ab");
    `checks(F_P, "\"ab\"");
    `checks(fmts(hide("%p"), ab), "\"ab\"");
    `checks(F_I, "<   -5|>");
    `checks(fmti(hide("<%5d|>"), -5), "<   -5|>");
    `checks(F_R, " 3.14");
    `checks(fmtr(hide("%5.2f"), 3.14159), " 3.14");

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
