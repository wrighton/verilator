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
  // So does one calling a task that waits
  task automatic waiter();
    #1;
  endtask
  assert property (@(posedge clk) a s_until b)
  else waiter();
  // Not one that does not wait, nor a cover, which runs no action there
  assert property (@(posedge clk) a s_until b)
  else begin
    fork
      $display("failed");
    join
    // verilator lint_off WAITCONST
    wait (1);
    // verilator lint_on WAITCONST
  end
  cover property (@(posedge clk) a s_until b) begin
    #1 $display("covered");
  end
  // Of a weak one it does not
  assert property (@(posedge clk) a until b)
  else begin
    #1 $display("failed");
  end
endmodule
