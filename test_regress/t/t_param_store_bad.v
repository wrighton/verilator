// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t #(
    string S = "<unset>"
);

  string q[$];

  initial begin
    $value$plusargs("S=%s", S);  // BAD assignment to S
    // verilator lint_off ASSIGNEQEXPR
    void'(q.sum with (int'((S = item) != "")));  // BAD assignment to S
    // verilator lint_on ASSIGNEQEXPR
    #1;  // Original bug got compile time error only with this line
    $display("S=%s", S);
    $finish;
  end

endmodule
