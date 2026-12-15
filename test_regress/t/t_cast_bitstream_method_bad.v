// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A bit-stream cast of a queue an array method returns, of another size than the fixed-size
// destination, is an error at run time (IEEE 1800-2023 6.24.3)

module t;
  initial begin
    int mq[$];
    int j;
    mq = '{5, -1, 7};
    j = int'(mq.find() with (item > 0));
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
