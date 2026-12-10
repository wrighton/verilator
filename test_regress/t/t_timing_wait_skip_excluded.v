// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Waits whose conditions call a function or a DPI import, read the time, format a string, query
// plusargs, read elements of an associative array or strings of a queue, or selects nested in
// selects too deeply, resume as their conditions change

import "DPI-C" function int dpi_get();
import "DPI-C" function void dpi_set(int value);

class Box;
  int q[$];
  int aa[int];
  int nq[$] = '{0, 0, 0, 0, 0, 0, 0, 0};
  string sq[$];
  int k = 0;
  function int first();
    return q.size() > 0 ? q[0] : -1;
  endfunction
endclass

class Waiter;
  Box box;
  string want = "11";
  int n_call = 0, n_time = 0, n_fmt = 0, n_plus = 0, n_dpi = 0, n_assoc = 0, n_str = 0;
  int n_nest = 0;
  task wait_call();
    wait (box.first() == 4);
    ++n_call;
  endtask
  task wait_time();
    wait (box.q.size() > 0 && $time >= 50);
    ++n_time;
  endtask
  task wait_fmt();
    wait ($sformatf("%0d", box.k) == want);
    ++n_fmt;
  endtask
  task wait_plus();
    wait (box.q.size() > 0 && $test$plusargs("never_given"));
    ++n_plus;
  endtask
  task wait_dpi();
    // verilator lint_off SIDEEFFECT
    wait (box.q.size() > 0 && dpi_get() == 3);
    // verilator lint_on SIDEEFFECT
    ++n_dpi;
  endtask
  task wait_assoc();
    wait (box.aa[2] == 1);
    ++n_assoc;
  endtask
  task wait_str();
    wait (box.sq.size() > 0 && box.sq[0] == "x");
    ++n_str;
  endtask
  // An index of many operations, whose select is too large to read again
  task wait_nest();
    wait (box.nq[((box.k + 1) * (box.k + 2) + (box.k + 3) * (box.k + 4)
                  + (box.k + 5) * (box.k + 6) + (box.k + 7) * (box.k + 8)
                  + (box.k + 9) * (box.k + 10) + (box.k + 11) * (box.k + 12)
                  + (box.k + 13) * (box.k + 14) + (box.k + 15) * (box.k + 16)
                  + (box.k + 17) * (box.k + 18) + (box.k + 19) * (box.k + 20)) % 8] == 9);
    ++n_nest;
  endtask
endclass

module t;
  Box box = new;
  Waiter w = new;

  initial begin
    w.box = box;
    fork
      w.wait_call();
      w.wait_time();
      w.wait_fmt();
      w.wait_plus();
      w.wait_dpi();
      w.wait_assoc();
      w.wait_str();
      w.wait_nest();
    join_none
    #10 box.q.push_back(4);
    #1;
    `checkd(w.n_call, 1);
    `checkd(w.n_time, 0);
    dpi_set(2);
    #1;
    `checkd(w.n_dpi, 0);
    dpi_set(3);
    #1;
    `checkd(w.n_dpi, 1);
    #43;
    `checkd(w.n_time, 1);
    box.k = 11;
    #1;
    `checkd(w.n_fmt, 1);
    `checkd(w.n_plus, 0);
    box.aa[2] = 1;
    #1;
    `checkd(w.n_assoc, 1);
    box.sq.push_back("x");
    #1;
    `checkd(w.n_str, 1);
    box.nq[6] = 9;
    #1;
    `checkd(w.n_nest, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
