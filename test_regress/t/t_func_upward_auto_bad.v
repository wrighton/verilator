// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// No hierarchical name may reference an automatic variable of a task or function, also
// one found upwards from an instance (IEEE 1800-2023 13.3.1, 13.4.2)

module sub;
  initial $display("%0d", at.loc);  // BAD
  // A formal of an automatic task
  initial $display("%0d", at.a);  // BAD
  // An automatic variable of a static function
  initial $display("%0d", sf.va);  // BAD
endmodule

module t;
  sub u ();
  task automatic at(int a);
    int loc;
    loc = a;
  endtask
  function int sf();
    automatic int va = 1;
    return va;
  endfunction
endmodule
