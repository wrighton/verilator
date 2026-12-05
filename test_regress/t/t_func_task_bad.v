// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2011 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;

  initial begin
    if (a_task(1'b0)) $stop;  // <--- Bad: Calling task _as_ function
  end

  task a_task;
    input ign;
  endtask

  typedef enum logic [3:0] {A = 1, B = 3, C = 7} e_t;
  e_t e = A;
  function void vf();
  endfunction

  initial begin
    $display("%0d", e.next(vf()));  // <--- Bad: void function as step
    $display("%0d", e.prev(a_task(1'b0)));  // <--- Bad: task as step
  end

endmodule
