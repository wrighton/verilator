// DESCRIPTION: Verilator: Verilog Test module
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

module t;
  int x1;
  initial begin
    t1(x1);
    $finish;
  end
  task t1(ref int x);
    x = #1 1;
  endtask

  task static untimed_ref(ref int x);  // <--- Warning, should be automatic
    x = 1;
  endtask

  task static untimed_constref(const ref int x);
    if (x != 0) $stop;
  endtask

  function int untimed_function(ref int x);
    return x;
  endfunction

  function void untimed_void(ref int x);
    x = 2;
  endfunction

  task const_forked(const ref int x);
    fork
      $display("%0d", x);
    join_none
  endtask

  task sampled(ref bit x, output bit y);
    y = $rose(x, @(posedge x));
  endtask

  initial begin
    int ref_actual;
    int constref_actual;
    ref_actual = 0;
    constref_actual = 0;
    untimed_ref(ref_actual);
    untimed_constref(constref_actual);
  end
endmodule
