// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_within(gotv,lov,hiv) do if ((gotv) < (lov) || (gotv) > (hiv)) begin $write("%%Error: %s:%0d:  got=%0d not in [%0d:%0d]\n", `__FILE__,`__LINE__, (gotv), (lov), (hiv)); `stop; end while(0);
// verilog_format: on

// A wide random variable bounded only from below, or below a bound that is not a power of two,
// takes each value between its bounds with equal probability (IEEE 1800-2023 18.5.9), without the
// solver, which this test's run does not have

class Lower;
  rand bit [109:0] value;
  constraint bound_c {value >= (110'h3 << 108);}
endclass

class Upper;
  rand bit [94:0] value;
  constraint bound_c {value <= 95'h2aaa_aaaa_aaaa_aaaa_aaaa_aaaa;}
endclass

module t;
  localparam int N = 1000;
  // About 5.5 sigma of a fair bit over N draws
  localparam int LO = N / 2 - 87;
  localparam int HI = N / 2 + 87;

  int ones[110];
  int quarter[4];
  int randomize_result;
  Lower lower;
  Upper upper;

  initial begin
    lower = new;
    lower.srandom(9);
    foreach (ones[i]) ones[i] = 0;
    for (int n = 0; n < N; ++n) begin
      randomize_result = lower.randomize();
      `checkd(randomize_result, 1);
      `checkd(lower.value[109:108], 2'b11);
      for (int i = 0; i < 108; ++i) ones[i] += int'(lower.value[i]);
    end
    for (int i = 0; i < 108; ++i) `check_within(ones[i], LO, HI);

    // [0, H] with H = 2^93 + 2^91 + ..., about 4/3 of 2^93: the top two bits are 00 with
    // probability 3/4 and 01 with probability 1/4
    upper = new;
    upper.srandom(10);
    foreach (quarter[i]) quarter[i] = 0;
    for (int n = 0; n < N; ++n) begin
      randomize_result = upper.randomize();
      `checkd(randomize_result, 1);
      if (upper.value > 95'h2aaa_aaaa_aaaa_aaaa_aaaa_aaaa) `stop;
      quarter[upper.value[94:93]]++;
    end
    // About 5.5 sigma: sqrt(N * 3/4 * 1/4) is 13.7
    `check_within(quarter[0], 750 - 75, 750 + 75);
    `check_within(quarter[1], 250 - 75, 250 + 75);
    `checkd(quarter[2], 0);
    `checkd(quarter[3], 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
