// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// Known limits: a $finish ends its process (IEEE 1800-2023 20.2) only where it is a statement
// of an initial, or of an always with a timing control. One in a task returns to its caller,
// one in a named block that another process disables by name, run as a process of its own,
// ends only the block, and one in an always_ff or another always lets later statements run,
// so an error after it still runs and fails the run.
module t;
  task automatic finish_task();
    $finish;
  endtask
  initial begin
    #1;
    if ($test$plusargs("ff")) begin
      #5;
    end
    else if ($test$plusargs("task")) begin
      finish_task();
    end
    else begin
      begin : blk
        #0 $finish;
      end
    end
    $fatal(1, "Reached after $finish");
  end
  initial #2 disable blk;
  bit clk;
  initial if ($test$plusargs("ff")) #1 clk = 1;
  always_ff @(posedge clk) begin
    $finish;
    $fatal(1, "Reached after $finish");
  end
endmodule
