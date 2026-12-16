// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;

  integer a[];

  string s;

  // A queue of dynamic arrays, not equivalent to a dynamic array's queues
  int qd[$:1][];
  int dq[][$];

  initial begin
    s = "str";
    a = new[s];  // Bad
    dq = new[1] (qd);  // Bad
  end

endmodule
