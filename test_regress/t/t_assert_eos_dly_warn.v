// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic a, b;
  // An action that waits, of a strong property, also runs at the end of simulation
  assert property (@(posedge clk) a s_until b)
  else begin
    #1 $display("failed");
  end
  // Reported at its first wait
  logic en;
  assert property (@(posedge clk) a s_until b)
  else begin
    #1;
    wait (en);
  end
  // So does one calling a task that waits
  task automatic waiter();
    #1;
  endtask
  assert property (@(posedge clk) a s_until b)
  else waiter();
  // So does one calling a virtual task, an override of which may wait
  class Base;
    virtual task run();
    endtask
  endclass
  Base base = new;
  assert property (@(posedge clk) a s_until b)
  else base.run();
  // So does one of a cover, covered by a pending attempt on a tick at the end
  cover property (@(posedge clk) a s_until b) begin
    #1 $display("covered");
  end
  // Not one that does not wait: of a fork joined without a wait, a wait on a constant true
  // condition, a join_none fork, whose processes do not start there, or a branch a constant
  // condition, also of parameters, never takes
  localparam bit OK = 1;
  assert property (@(posedge clk) a s_until b)
  else begin
    fork
      $display("failed");
    join
    // verilator lint_off WAITCONST
    wait (1);
    wait (OK);
    // verilator lint_on WAITCONST
    fork
      #1 $display("failed");
    join_none
    if (0) #1 $display("failed");
    if (OK && !OK) #1 $display("failed");
  end
  // Of a weak one it does not
  assert property (@(posedge clk) a until b)
  else begin
    #1 $display("failed");
  end
endmodule
