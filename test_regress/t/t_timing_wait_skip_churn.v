// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A wait reading an element written at each step resumes as when its condition is evaluated at
// every step

class Waiter;
  int q[$] = '{0};
  int k = 0;
  int n = 0;
  task wait_elem();
    wait (q[k] == 3);
    ++n;
  endtask
endclass

module t;
  Waiter w = new;

  initial begin
    fork
      w.wait_elem();
    join_none
    #1;
    repeat (400) begin
      w.q[0] = w.q[0] == 1 ? 2 : 1;
      #1;
    end
    `checkd(w.n, 0);
    w.q[0] = 3;
    #1;
    `checkd(w.n, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
