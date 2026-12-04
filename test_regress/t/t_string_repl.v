// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);

  integer cyc = 0;

  string s, s2;
  logic [11:0] w = 12'h041;

  function automatic string pass(string a);
    return a;
  endfunction
  task automatic chk_len(string a, int exp);
    if (a.len() != exp) $stop;
  endtask

  // Test loop
  always @(posedge clk) begin
    cyc <= cyc + 1;
    s = {s2, {cyc{"*"}}};
    if (cyc != s.len()) $stop;
    if (cyc == 0 && s != "") $stop;
    if (cyc == 1 && s != "*") $stop;
    if (cyc == 2 && s != "**") $stop;
    if (cyc == 3 && s != "***") $stop;
    if (cyc == 4 && s != "****") $stop;
    if (cyc == 5 && s != "*****") $stop;
    // A replication of a string literal given as a string argument is a string replication
    chk_len({cyc{"ab"}}, 2 * cyc);
    if (pass({cyc{"*"}}) != s) $stop;
    if (pass({2{"ab"}}) != "abab") $stop;
    // A replication of other values is not, so is converted as a whole
    if (pass({2{w}}).len() != 3) $stop;
    if (pass({2{12'h041}}).len() != 3) $stop;
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
