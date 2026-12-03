// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A fixed-size array compared with a row of a queue or dynamic array not randomized, that a
// random index selects: compared element by element, a row past the last one reading zeros
// (IEEE 1800-2023 7.4.5)
class Rows;
  rand bit [7:0] frame[2];
  rand bit [7:0] f2[2];
  bit [7:0] q[$][2];
  bit [7:0] d[][2];
  rand int idx;
  rand int j;
  constraint cq {
    idx inside {[0 : 3]};
    frame == q[idx];
  }
  constraint cd {
    j inside {[0 : 2]};
    f2 != d[j];
    f2[0] inside {8'h40, 8'h50};
    f2[1] inside {8'h41, 8'h51};
  }
  function new();
    q = '{'{8'h10, 8'h11}, '{8'h20, 8'h21}, '{8'h30, 8'h31}};
    d = new[2];
    d[0] = '{8'h40, 8'h41};
    d[1] = '{8'h50, 8'h51};
  endfunction
endclass

module t;
  initial begin
    automatic Rows r = new;
    automatic bit seen[4];
    automatic bit seen_j[3];
    int ok;
    repeat (80) begin
      ok = r.randomize();
      `checkd(ok, 1);
      seen[r.idx] = 1'b1;
      seen_j[r.j] = 1'b1;
      if (r.idx < 3) begin
        `checkd(r.frame[0], r.q[r.idx][0]);
        `checkd(r.frame[1], r.q[r.idx][1]);
      end
      else begin
        `checkd(r.frame[0], 8'h0);
        `checkd(r.frame[1], 8'h0);
      end
      if (r.j < 2) `checkd(r.f2 != r.d[r.j], 1);
    end
    foreach (seen[i]) `checkd(seen[i], 1'b1);
    foreach (seen_j[i]) `checkd(seen_j[i], 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
