// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// std::randomize() draws from the calling process's RNG, so reseeding the process replays it
// (IEEE 1800-2023 18.13.3, 18.14.1, 18.14.2)
module t;
  initial begin
    process p;
    int first[6];
    int x;
    p = process::self();
    // Unconstrained
    p.srandom(4);
    foreach (first[i]) begin
      if (std::randomize(x) != 1) $fatal(1, "randomize failed");
      first[i] = x;
    end
    p.srandom(4);
    foreach (first[i]) begin
      if (std::randomize(x) != 1) $fatal(1, "randomize failed");
      if (x != first[i]) $fatal(1, "unconstrained draw %0d: %0d != %0d", i, x, first[i]);
    end
    // A draw advances the process's generator, as $urandom then shows
    p.srandom(9);
    void'(std::randomize(x));
    first[0] = $urandom;
    p.srandom(9);
    if ($urandom == first[0]) $fatal(1, "std::randomize() did not draw from the process");
    // Restoring the process's state replays it
    begin
      string state;
      int again;
      state = p.get_randstate();
      void'(std::randomize(x));
      again = x;
      p.set_randstate(state);
      void'(std::randomize(x));
      if (x != again) $fatal(1, "restored draw: %0d != %0d", x, again);
    end
    // Values wider than 32 and than 64 bits
    begin
      bit [47:0] w48;
      bit [47:0] w48first;
      bit [99:0] w100;
      bit [99:0] w100first;
      p.srandom(11);
      void'(std::randomize(w48));
      void'(std::randomize(w100));
      w48first = w48;
      w100first = w100;
      p.srandom(11);
      void'(std::randomize(w48));
      void'(std::randomize(w100));
      if (w48 != w48first || w100 != w100first) $fatal(1, "wide draws not replayed");
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
