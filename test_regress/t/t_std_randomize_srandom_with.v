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
    if (std::randomize(
            x, y
        ) with {
          x + y == 1000;
          x inside {[0 : 1000]};
        } != 1)
      $fatal(1, "randomize failed");
    values[i] = x;
  end
endfunction

// Draws of the solver, with constraints it does not sample directly, from the current process
task automatic draws4(output int values[4]);
  int x;
  int y;
  foreach (values[i]) begin
    if (std::randomize(
            x, y
        ) with {
          x * 3 + y * 5 == 1001;
          x inside {[0 : 300]};
          y > 10;
        } != 1)
      $fatal(1, "randomize failed");
    values[i] = x;
  end
endtask

// The same, waiting after each draw, so processes drawing meanwhile interleave with it
task automatic drawsWaiting(input int seed, output int values[4]);
  process p;
  int x;
  int y;
  p = process::self();
  p.srandom(seed);
  foreach (values[i]) begin
    if (std::randomize(
            x, y
        ) with {
          x + y == 1000;
          x inside {[0 : 1000]};
        } != 1)
      $fatal(1, "randomize failed");
    values[i] = x;
    #1;
  end
endtask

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
    // Processes drawing in turn at one call site draw as each would alone
    begin
      int a[4];
      int b[4];
      int aAlone[4];
      int bAlone[4];
      fork
        drawsWaiting(5, a);
        drawsWaiting(9, b);
      join
      drawsWaiting(5, aAlone);
      drawsWaiting(9, bAlone);
      if (a != aAlone || b != bAlone) $fatal(1, "interleaved processes drew differently");
    end
    // Reseeding the process, or restoring a state saved as it was seeded, replays what the
    // solver drew for it
    begin
      int first[4];
      int again[4];
      string state;
      p.srandom(13);
      draws4(first);
      p.srandom(13);
      draws4(again);
      if (first != again) $fatal(1, "srandom did not replay the solver's values");
      p.srandom(14);
      state = p.get_randstate();
      draws4(first);
      p.set_randstate(state);
      draws4(again);
      if (first != again) $fatal(1, "set_randstate did not replay the solver's values");
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
