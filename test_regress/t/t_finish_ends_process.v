// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A $finish ends its process (IEEE 1800-2023 20.2), so an error after it in the process,
// also after a loop, a wait, a delay or event control or an immediate assertion, does not fail
// the run, whose final blocks run
module t;
  int n;
  event e;
  initial begin
    #1;
    if ($test$plusargs("loop")) begin
      repeat (3) begin
        ++n;
        if (n == 2) $finish;
        $display("loop %0d", n);
      end
      $display("Not reached after the loop");
    end
    else if ($test$plusargs("wait")) begin
      wait (n == 0) $finish;
    end
    else if ($test$plusargs("assert")) begin
      assert (n == 1)
      else $finish;
    end
    else if ($test$plusargs("delay")) begin
      #1 $finish;
    end
    else if ($test$plusargs("event")) begin
      @(e) $finish;
    end
    else if ($test$plusargs("always")) begin
      #2;
    end
    else if ($test$plusargs("deferred")) begin
      // Its action runs later, in the Observed region, so the process goes on
      assert #0 (n == 1)
      else $finish;
      $display("After deferred assertion");
      #1;
    end
    else begin
      $finish;
    end
    $display("Not reached");
    $fatal(1, "Not reached");
  end
  initial #2->e;
  // An always with a timing control is a process its $finish ends as well
  always begin
    #1;
    if ($test$plusargs("always")) begin
      $finish;
      $fatal(1, "Not reached in always");
    end
  end
  final $display("Final n=%0d", n);
endmodule
