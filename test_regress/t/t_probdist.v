// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2022 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  integer seed;
  integer r;
  integer sum;

  initial begin
    begin
      // The arguments other than the seed are integer, so keep the carry of a narrower value
      logic [2:0] w3;
      integer useed;
      integer u;
      w3 = 3'($urandom_range(4, 4));
      useed = 1;
      u = $dist_uniform(useed, w3 + w3, w3 + w3);
      `checkd(u, 8);
      useed = 1;
      u = $dist_chi_square(useed, w3 + w3);
      begin
        integer eseed;
        integer e;
        eseed = 1;
        e = $dist_chi_square(eseed, 8);
        `checkd(u, e);
      end
      // Each argument other than the seed, compared by value with the same seed
      begin
        integer s1;
        integer s2;
        s1 = 3;
        s2 = 3;
        s1 = 32'h1020_3040;
        s2 = 32'h1020_3040;
        `checkd($dist_uniform(s1, 0, w3 + w3), $dist_uniform(s2, 0, 8));
        s1 = 3;
        s2 = 3;
        `checkd($dist_normal(s1, w3 + w3, w3 + w3), $dist_normal(s2, 8, 8));
        `checkd($dist_erlang(s1, w3 + w3, w3 + w3), $dist_erlang(s2, 8, 8));
        `checkd($dist_exponential(s1, w3 + w3), $dist_exponential(s2, 8));
        `checkd($dist_poisson(s1, w3 + w3), $dist_poisson(s2, 8));
        `checkd($dist_t(s1, w3 + w3), $dist_t(s2, 8));
      end
    end
    //=======
    seed = 1234;
    r = $dist_chi_square(seed, 5);
    `checkd(seed, 923940542);
    `checkd(r, 8);
    sum = 1;
    repeat (20) sum += $dist_chi_square(seed, 5);
    `checkd(sum, 130);
    sum = 1;
    repeat (20) sum += $dist_chi_square(seed, -5);
    `checkd(sum, 1);
    sum = 1;
    repeat (20) sum += $dist_chi_square(seed, 2);
    `checkd(sum, 30);

    //=======
    seed = 1234;
    r = $dist_erlang(seed, 5, 10);
    `checkd(seed, 1025211431);
    `checkd(r, 19);
    sum = 1;
    repeat (20) sum += $dist_erlang(seed, 5, 10);
    `checkd(sum, 173);
    sum = 1;
    repeat (20) sum += $dist_erlang(seed, 5, -10);
    `checkd(sum, -241);

    //=======
    seed = 1234;
    r = $dist_exponential(seed, 5);
    `checkd(seed, 85231147);
    `checkd(r, 20);
    sum = 1;
    repeat (20) sum += $dist_exponential(seed, 5);
    `checkd(sum, 104);

    //=======
    seed = 1234;
    r = $dist_normal(seed, 5, 10);
    `checkd(seed, -1570070672);
    `checkd(r, 4);
    sum = 1;
    repeat (20) sum += $dist_normal(seed, 5, 10);
    `checkd(sum, 114);

    //=======
    seed = 1234;
    r = $dist_poisson(seed, 5);
    `checkd(seed, 418012337);
    `checkd(r, 2);
    sum = 1;
    repeat (20) sum += $dist_poisson(seed, 5);
    `checkd(sum, 111);

    //=======
    seed = 1234;
    r = $dist_t(seed, 5);
    `checkd(seed, -797481412);
    `checkd(r, 0);
    sum = 1;
    repeat (20) sum += $dist_t(seed, 5);
    `checkd(sum, -2);

    //=======
    seed = 1234;
    r = $dist_uniform(seed, 5, 10);
    `checkd(seed, 85231147);
    `checkd(r, 5);
    sum = 1;
    repeat (20) sum += $dist_uniform(seed, 5, 10);
    `checkd(sum, 147);

    seed = 1234;
    r = $dist_uniform(seed, 10, 5);
    `checkd(r, 10);
    sum = 1;
    repeat (20) sum += $dist_uniform(seed, -2147483648, -20);
    `checkd(sum, 1768955681);
    sum = 1;
    repeat (20) sum += $dist_uniform(seed, 20, 2147483647);
    `checkd(sum, 1534326415);
    sum = 1;
    repeat (20) sum += $dist_uniform(seed, -2147483648, 2147483647);
    `checkd(sum, 1394525852);
    seed = 0;
    sum = 1;
    repeat (20) sum += $dist_uniform(seed, -10, 100);
    `checkd(seed, 1003647461);
    `checkd(sum, 896);

    // Results outside the int range, and NaN, give -2147483648 as the IEEE
    // reference code does on x86
    seed = 1;
    r = $dist_normal(seed, 2147483647, 2147483647);
    `checkd(r, -2147483648);
    seed = 1234;
    r = $dist_normal(seed, -2147483648, 2147483647);
    `checkd(r, -2147483648);
    seed = 1234;
    r = $dist_exponential(seed, 2147483647);
    `checkd(r, -2147483648);
    seed = 1234;
    r = $dist_erlang(seed, 2, 2147483647);
    `checkd(r, -2147483648);
    // A zero mean times the logarithm of an underflowed product is NaN
    seed = 1234;
    r = $dist_erlang(seed, 2000, 0);
    `checkd(r, -2147483648);
    // Seed whose next draw is the largest the generator makes, just past the
    // top of the range; it converts as above, giving the bottom of the range
    seed = -1271221770;
    r = $dist_uniform(seed, 0, 2147483647);
    `checkd(r, 0);
    seed = -1271221770;
    r = $dist_uniform(seed, -2147483648, 2147483646);
    `checkd(r, -2147483648);
    seed = -1271221770;
    r = $dist_uniform(seed, -2147483648, 2147483647);
    `checkd(r, -2147483648);

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
