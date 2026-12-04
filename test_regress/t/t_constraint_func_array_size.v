// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The size of an array argument that a function of a constraint returns is the size the solve
// gives the array (IEEE 1800-2023 18.5.11), also on the first call, where it had another size

class Cls;
  rand bit [3:0] q[$];
  rand bit [3:0] d[];
  rand int nq;
  rand int nd;

  function int qsize(bit [3:0] a[$]);
    return a.size();
  endfunction
  function int dsize(bit [3:0] a[]);
    return a.size() + 1;
  endfunction

  constraint c {
    q.size() inside {[1 : 5]};
    d.size() inside {[2 : 6]};
    nq == qsize(q);
    nd == dsize(d);
  }
endclass

module t;
  initial begin
    int ok;
    repeat (8) begin
      // A new object each time, so each first call starts from empty arrays
      automatic Cls obj = new;
      repeat (3) begin
        ok = obj.randomize();
        `checkd(ok, 1);
        `checkd(obj.nq, obj.q.size());
        `checkd(obj.nd, obj.d.size() + 1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
