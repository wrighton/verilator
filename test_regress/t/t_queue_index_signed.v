// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A signed index narrower than an integer is negative with its top bit set, whatever expression
// gives it, so it selects no element (IEEE 1800-2023 7.4.5, 7.10.1, 11.5.1)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  typedef bit signed [0:0] bit_t;
  int x;
  int que[$];
  int dyn[];
  int nested[$][$];

  initial begin
    que = '{10, 11, 12};
    dyn = new[3];
    dyn[0] = 20;
    dyn[1] = 21;
    nested.push_back(que);
    nested.push_back(que);
    x = $c("1");

    // Each condition is true, so -1 as a signed bit
    `checkd(que[signed'(!(2 < x))], 0);
    `checkd(que[signed'(x < 5)], 0);
    `checkd(que[signed'(!(x != 1))], 0);
    `checkd(que[signed'(!(x > 0 && x == 4))], 0);
    `checkd(dyn[signed'(!(2 < x))], 0);
    `checkd(nested[1][signed'(!(2 < x))], 0);
    que[signed'(!(2 < x))] = 1;
    dyn[signed'(!(2 < x))] = 2;
    `checkd(que[1], 11);
    `checkd(dyn[1], 21);

    // Through another cast, which keeps the signedness or gives its own (IEEE 1800-2023 6.24.1)
    `checkd(que[1'(signed'(x > 0 && x < 5))], 0);
    `checkd(dyn[1'(signed'(x > 0 && x < 5))], 0);
    `checkd(que[bit_t'(x > 0 && x < 5)], 0);
    `checkd(que[bit_t'(!(2 < x))], 0);
    `checkd(que[1'(x > 0 && x < 5)], 11);
    que[1'(signed'(x > 0 && x < 5))] = 3;
    `checkd(que[1], 11);

    // From the back
    `checkd(que[$ + signed'(!(2 < x))], 11);
    `checkd(que[$ - signed'(!(2 < x))], 0);

    // The same bit when unsigned, and one that is clear
    `checkd(que[!(2 < x)], 11);
    `checkd(que[$ - !(2 < x)], 11);
    `checkd(dyn[unsigned'(!(2 < x))], 21);
    `checkd(que[signed'(!(x < 2))], 10);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
