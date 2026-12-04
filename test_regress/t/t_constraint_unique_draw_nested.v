// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The leaves of an array of arrays, distinct (IEEE 1800-2023 18.5.4), as a uniqueness group of
// whole arrays: drawn, or found too many for their values at once

typedef int unsigned int_arr_t[];

// Dynamic rows of a fixed-size array, a permutation of their values
class Rows;
  localparam int N = 2048;
  rand int_arr_t v[4];
  constraint c {
    foreach (v[r, j]) v[r][j] inside {[0 : N - 1]};
    unique {v};
  }
  function new;
    foreach (v[r]) v[r] = new[N / 4];
  endfunction
endclass

// A fixed-size array of fixed-size arrays, of every value of its leaves
class Fixed;
  rand bit [7:0] u[4][64];
  constraint c {
    foreach (u[r, j]) u[r][j] inside {[0 : 255]};
    unique {u};
  }
endclass

// With an array of one dimension
class Mixed;
  rand int_arr_t v[2];
  rand int unsigned w[40];
  constraint c {
    foreach (v[r, j]) v[r][j] inside {[0 : 99]};
    foreach (w[i]) w[i] inside {[0 : 99]};
    unique {v, w};
  }
  function new;
    foreach (v[r]) v[r] = new[30];
  endfunction
endclass

// More leaves than values
class Few;
  rand int_arr_t v[2];
  constraint c {
    foreach (v[r, j]) v[r][j] inside {[0 : 9]};
    unique {v};
  }
  function new;
    foreach (v[r]) v[r] = new[6];
  endfunction
endclass

module t;
  initial begin
    automatic Rows rows = new;
    automatic Fixed fixed = new;
    automatic Mixed mixed = new;
    automatic Few few = new;
    int ok;
    repeat (3) begin
      automatic bit seen[int unsigned];
      ok = rows.randomize();
      `checkd(ok, 1);
      foreach (rows.v[r, j]) begin
        `checkd(rows.v[r][j] < 2048, 1);
        `checkd(seen.exists(rows.v[r][j]), 0);
        seen[rows.v[r][j]] = 1;
      end
      `checkd(seen.size(), 2048);
    end
    repeat (3) begin
      automatic bit seen[bit [7:0]];
      ok = fixed.randomize();
      `checkd(ok, 1);
      foreach (fixed.u[r, j]) begin
        `checkd(seen.exists(fixed.u[r][j]), 0);
        seen[fixed.u[r][j]] = 1;
      end
      `checkd(seen.size(), 256);
    end
    repeat (3) begin
      automatic bit seen[int unsigned];
      ok = mixed.randomize();
      `checkd(ok, 1);
      foreach (mixed.v[r, j]) begin
        `checkd(mixed.v[r][j] < 100, 1);
        `checkd(seen.exists(mixed.v[r][j]), 0);
        seen[mixed.v[r][j]] = 1;
      end
      foreach (mixed.w[i]) begin
        `checkd(mixed.w[i] < 100, 1);
        `checkd(seen.exists(mixed.w[i]), 0);
        seen[mixed.w[i]] = 1;
      end
    end
    // Its values left as they were (IEEE 1800-2023 18.6.3)
    ok = few.randomize();
    `checkd(ok, 0);
    foreach (few.v[r, j]) `checkd(few.v[r][j], 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
