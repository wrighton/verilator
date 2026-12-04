// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A uniqueness group of an array of rows resized between calls: its elements counted as
// registered for each call, so drawn as a permutation, or found more than their values at once

class Rows;
  rand int unsigned d[][];
  constraint c {
    foreach (d[i, j]) d[i][j] inside {[0 : 39]};
    unique {d};
  }
  function void shape(int rows, int cols);
    d = new[rows];
    foreach (d[i]) d[i] = new[cols];
  endfunction
endclass

module t;
  initial begin
    automatic Rows rows = new;
    int ok;
    rows.shape(1, 1);
    ok = rows.randomize();
    `checkd(ok, 1);
    // A permutation of the 40 values
    rows.shape(4, 10);
    repeat (3) begin
      automatic bit seen[int unsigned];
      ok = rows.randomize();
      `checkd(ok, 1);
      foreach (rows.d[i, j]) begin
        `checkd(rows.d[i][j] < 40, 1);
        `checkd(seen.exists(rows.d[i][j]), 0);
        seen[rows.d[i][j]] = 1;
      end
      `checkd(seen.size(), 40);
    end
    // More elements than values: fails, leaving the values (IEEE 1800-2023 18.6.3)
    rows.shape(5, 9);
    ok = rows.randomize();
    `checkd(ok, 0);
    foreach (rows.d[i, j]) `checkd(rows.d[i][j], 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
