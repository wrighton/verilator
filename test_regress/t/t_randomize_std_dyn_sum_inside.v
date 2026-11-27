// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // Of a new dynamic array each call, as of a function called again, the sum of its elements
  // within a range: randomize() succeeds, with a sum in the range
  function automatic void check_bits(int n);
    bit bits[] = new[n];
    int ok;
    int sum = 0;
    ok = std::randomize(bits) with {
      (bits.sum() with (int'(item))) inside {[2 : 3]};
    };
    `checkd(ok, 1);
    `checkd(bits.size(), n);
    foreach (bits[i]) sum += int'(bits[i]);
    if (sum < 2 || sum > 3) begin
      $write("%%Error: %s:%0d: n=%0d sum=%0d\n", `__FILE__, `__LINE__, n, sum);
      `stop;
    end
  endfunction

  initial begin
    for (int call = 0; call < 16; ++call) check_bits(8);
    for (int call = 0; call < 4; ++call) check_bits(31);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
