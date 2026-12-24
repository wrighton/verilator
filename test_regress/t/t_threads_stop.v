// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The simulation ends in some of the processes, while several threads run them

module t (
    input clk
);
  int cyc = 0;
  int procs = 0;  // Processes to end the simulation in, a bit for each
  string how = "";

  initial begin
    void'($value$plusargs("procs=%d", procs));
    void'($value$plusargs("how=%s", how));
  end

  always_ff @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 5 && procs[4]) begin
      $display("Process 4 ends");
      if (how == "stop") $stop;
      if (how == "fatal") $fatal(1, "Fatal in process 4");
      if (how == "assert") assert (cyc != 5) else $error("Failed in process 4");
    end
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  for (genvar i = 0; i < 4; ++i) begin : gen_proc
    always_ff @(posedge clk) begin
      if (cyc == 5 && procs[i]) begin
        $display("Process %0d ends", i);
        if (how == "stop") $stop;
        if (how == "fatal") $fatal(1, "Fatal in process %0d", i);
        if (how == "assert") assert (cyc != 5) else $error("Failed in process %0d", i);
      end
    end
  end
endmodule
