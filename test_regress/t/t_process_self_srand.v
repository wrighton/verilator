// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`ifdef verilator
 `define optimize_barrier $c("/*IMPURITY*/")
`else
 `define optimize_barrier
`endif
// verilog_format: on

class Cls;
  rand int x;
endclass

module t;
  function process p();
    `optimize_barrier;
    return process::self();
  endfunction

  initial begin
    int x;
    int y;
    process::self().srandom(7);
    x = $urandom();
    y = $urandom();
    if (x == y) $stop;
    p().srandom(7);
    y = $urandom();
    if (x != y) $stop;
    begin
      // The seed is an int argument, so keeps the carry of a narrower value
      logic [1:0] seed;
      int expected[4];
      seed = 2'($urandom_range(2, 2));
      process::self().srandom(4);
      foreach (expected[i]) expected[i] = $urandom();
      process::self().srandom(seed + seed);
      foreach (expected[i]) begin
        y = $urandom();
        if (y != expected[i]) begin
          $fatal(1, "draw %0d after srandom(seed + seed): %0d != %0d", i, y, expected[i]);
        end
      end
    end
    begin
      // An object's srandom() seed is an int argument too (IEEE 1800-2023 18.13.3)
      logic [1:0] seed;
      Cls c;
      int expected[4];
      c = new;
      seed = 2'($urandom_range(2, 2));
      c.srandom(4);
      foreach (expected[i]) begin
        if (c.randomize() != 1) $fatal(1, "randomize failed");
        expected[i] = c.x;
      end
      c.srandom(seed + seed);
      foreach (expected[i]) begin
        if (c.randomize() != 1) $fatal(1, "randomize failed");
        if (c.x != expected[i]) begin
          $fatal(1, "draw %0d after c.srandom(seed + seed): %0d != %0d", i, c.x, expected[i]);
        end
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
