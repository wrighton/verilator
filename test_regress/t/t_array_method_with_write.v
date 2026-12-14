// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  int q[$];
  int r[$];
  int r2[$];
  int n;
  int seed;
  int x;
  int k;

  initial begin
    // The results of a 'with' clause with a side effect are unpredictable (IEEE 1800-2023 7.12),
    // so only the clause's writes are checked
    // Test: an assignment in a 'with' clause writes its variable
    q = '{30, 10, 20};
    n = 0;
    // verilator lint_off ASSIGNEQEXPR
    r = q.min with ((n = item));
    `checkh(n inside {30, 10, 20}, 1'b1);
    // Test: and in a 'with' clause of the receiver or an argument of a built-in method
    n = 0;
    k = q.find with ((n = item) > 0).size();
    `checkh(n inside {30, 10, 20}, 1'b1);
    n = 0;
    q.push_back(q.sum with ((n = item)));
    `checkh(n inside {30, 10, 20}, 1'b1);
    `checkh(q.size(), 4);
    // verilator lint_on ASSIGNEQEXPR
    // Test: an output argument of a system function in a 'with' clause is written
    q = '{30, 10, 20};
    x = 0;
    r = q.max with ($sscanf("7", "%d", x) * 0 + item);
    `checkh(x, 7);
    x = 0;
    k = q.find with ($sscanf("8", "%d", x) > 0).size();
    `checkh(x, 8);
    seed = 5;
    r = q.min with (item ^ $random(seed));
    `checkh(seed != 5, 1'b1);
    // Test: an output argument writes the array the method reads
    r2 = '{7};
    // verilator lint_off CASTCONST
    r = q.max with ($cast(q, r2) + item);
    // verilator lint_on CASTCONST
    `checkh(q.size(), 1);
    `checkh(q[0], 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
