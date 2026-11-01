// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  static int last;
  static function int twice(int a);
    last = a + a;
    return last;
  endfunction
endclass

// The number at the start of a text; its variable is static, one for all the calls
function static int leading_number(string text);
  int value;
  value = 0;
  for (int i = 0; i < text.len() && text[i] != ":"; ++i) value = value * 10 + int'(text[i]) - 48;
  return value;
endfunction

// If a text is longer than an odd number of the lengths of +steps=
function automatic bit odd_steps(string text);
  string steps;
  string rest;
  int longer = 0;
  if ($value$plusargs("steps=%s", steps) == 0) return 1'b0;
  for (int i = 0; i < steps.len(); ++i) begin
    if (i != 0 && steps[i-1] != ":") continue;
    rest = steps.substr(i, steps.len() - 1);
    if (text.len() > leading_number(rest)) ++longer;
  end
  return longer % 2 == 1;
endfunction

module leaf #(
    parameter string TEXT = ""
) (
    output logic odd
);
  // Constant inputs, so evaluated once at initialization, with odd_steps not inlined
  assign odd = odd_steps(TEXT);
endmodule

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  logic [3:0] odd;
  leaf #(.TEXT("")) u0 (.odd(odd[0]));
  leaf #(.TEXT("four")) u1 (.odd(odd[1]));
  leaf #(.TEXT("sixsix")) u2 (.odd(odd[2]));
  leaf #(.TEXT("twelve12long")) u3 (.odd(odd[3]));

  // Two calls, each with its own automatic variables
  wire [1:0] odd12 = {odd_steps("four"), odd_steps("sixsix")};

  // Constant arguments, but reads a module variable, so inlined to follow it
  int m;
  function int plus_m(int a);
    return m + a;
  endfunction
  wire integer m_p3 = plus_m(3);

  // Writes a module variable, so inlined
  int flag;
  function int set_flag();
    flag = 1;
    return 2;
  endfunction
  wire integer two = set_flag();

  // Read-write access after a write, so not inlined
  function int pop_first();
    int q[$];
    q = {7, 8};
    return q.pop_front();
  endfunction
  wire integer seven = pop_first();

`ifdef VERILATOR
  // Public, so inlined
  // verilator lint_off UNOPTPUBLIC
  function bit pub_odd();
    /*verilator public*/
    return odd_steps("twelve12long");
  endfunction
  // verilator lint_on UNOPTPUBLIC
  wire pub_long = pub_odd();
`else
  wire pub_long = 1'b1;
`endif

  // Calls impure functions that are never inlined, so not checked, and a blocking trigger
  function automatic int fact(int n);
    static int depth;
    depth = n;
    return n <= 1 ? 1 : n * fact(n - 1);
  endfunction
  function int sq(int a);
    return a * a;
  endfunction
  function int fact_twice(int a);
    event e;
    ->e;
    return fact(a) + Cls::twice(a) + sq(a);
  endfunction
  wire integer fact_tw = fact_twice(3);
  // A function never inlined, and a pure function, so inlined
  wire integer fact_sq = fact(4) + sq(3);

  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    m <= m + 2;
    `checkd(m_p3, m + 3);
    if (cyc == 1) begin
      `checkd(odd, 4'b1010);
      `checkd(odd12, 2'b10);
      `checkd(flag, 1);
      `checkd(two, 2);
      `checkd(seven, 7);
      `checkd(pub_long, 1'b1);
      `checkd(fact_tw, 21);
      `checkd(fact_sq, 33);
    end
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
