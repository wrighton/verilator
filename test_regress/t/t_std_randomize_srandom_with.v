// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A constrained std::randomize() draws from the calling process's RNG, so reseeding the process
// replays it (IEEE 1800-2023 18.13.3, 18.14.1, 18.14.2)
// Draws of one call site from a process seeded with 'seed'
function automatic void draws(input int seed, output int values[4]);
  process p;
  int x;
  int y;
  p = process::self();
  p.srandom(seed);
  foreach (values[i]) begin
    if (std::randomize(x, y) with {x + y == 1000; x inside {[0 : 1000]};} != 1)
      $fatal(1, "randomize failed");
    values[i] = x;
  end
endfunction

module t;
  initial begin
    process p;
    int first[6];
    int x;
    p = process::self();
    p.srandom(7);
    foreach (first[i]) begin
      if (std::randomize(x) with {x inside {[0 : 1000]};} != 1) $fatal(1, "randomize failed");
      first[i] = x;
    end
    p.srandom(7);
    foreach (first[i]) begin
      if (std::randomize(x) with {x inside {[0 : 1000]};} != 1) $fatal(1, "randomize failed");
      if (x != first[i]) $fatal(1, "constrained draw %0d: %0d != %0d", i, x, first[i]);
    end
    // A draw advances the process's generator, as $urandom then shows
    p.srandom(7);
    if (std::randomize(x) with {x inside {[0 : 1000]};} != 1) $fatal(1, "randomize failed");
    first[0] = $urandom;
    p.srandom(7);
    if ($urandom == first[0]) $fatal(1, "std::randomize() did not draw from the process");
    // Restoring the process's state replays it
    begin
      string state;
      int again;
      state = p.get_randstate();
      if (std::randomize(x) with {x inside {[0 : 1000]};} != 1) $fatal(1, "randomize failed");
      again = x;
      p.set_randstate(state);
      if (std::randomize(x) with {x inside {[0 : 1000]};} != 1) $fatal(1, "randomize failed");
      if (x != again) $fatal(1, "restored draw: %0d != %0d", x, again);
    end
    // Processes seeded alike draw alike, the call site's prepared values not shared between them
    begin
      int a[4];
      int b[4];
      fork
        draws(3, a);
        draws(3, b);
      join
      if (a != b) $fatal(1, "processes seeded alike drew differently");
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
