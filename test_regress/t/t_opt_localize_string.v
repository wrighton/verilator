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

module sub #(
    parameter string WORD = ""
) (
    output logic starts
);
  // If the text of +given= starts with a word when read backwards
  function automatic bit starts_back(string word);
    string given;
    string back;
    if ($value$plusargs("given=%s", given) == 0) return 1'b0;
    foreach (given[i]) back = {string'(given[i]), back};
    return back.len() >= word.len() && back.substr(0, word.len() - 1) == word;
  endfunction

  // Constant inputs, so evaluated once
  assign starts = starts_back(WORD) && $test$plusargs("never") == 0;
endmodule

function automatic string text_of(int value);
  string digits;
  digits.itoa(value);
  return digits;
endfunction

module t (
    input clk
);
  int cyc = 0;
  string hot;
  logic [2:0] starts;

  sub #(.WORD("help")) u_a (.starts(starts[2]));
  sub #(.WORD("he")) u_b (.starts(starts[1]));
  sub #(.WORD("hell")) u_c (.starts(starts[0]));

  always @(posedge clk) begin
    cyc <= cyc + 1;
    // String locals of functions called in hot code stay members
    hot <= text_of(cyc);
    if (cyc == 3) begin
      `checks(hot, "2");
      `checkd(starts, 3'b011);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
