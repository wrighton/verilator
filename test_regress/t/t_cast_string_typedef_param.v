// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Casts to typedefs of string of string constants, as parameter values, compared in constant
// expressions and in a generate condition, and formatted with escaped percents, and of a packed
// constant

module t;
  typedef string str_t;
  typedef str_t str2_t;

  localparam string S = "hello";
  localparam string F = str_t'(S);
  localparam str_t G = str2_t'({S, "!"});
  localparam string H = str_t'("lit");
  localparam string P = $sformatf("%s", str_t'("a%%b"));
  localparam string K = str_t'(16'h4142);
  localparam bit EQ = (F == "hello");
  localparam bit NE = (G != "hello!");

  bit gen_ok = 1'b0;
  if (F == "hello") begin : g_eq
    initial gen_ok = 1'b1;
  end

  string v;

  initial begin
    v = str_t'(S);
    `checks(F, "hello");
    `checks(G, "hello!");
    `checks(H, "lit");
    `checks(P, "a%%b");
    `checks(K, "AB");
    `checks(v, "hello");
    `checkd(EQ, 1'b1);
    `checkd(NE, 1'b0);
    #1;
    `checkd(gen_ok, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
