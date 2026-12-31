// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Instances of a covergroup with a clocking event, held by variables of processes of which
// several may run at once

module t (
    input clk
);
  int value;

  covergroup cg @(posedge clk);
    coverpoint value;
  endgroup

  initial begin
    // In a loop
    for (int i = 0; i < 3; ++i) begin
      fork
        begin
          automatic cg c = new;
          @(posedge clk);
          $display("%0d", int'(c.get_inst_coverage()));
        end
      join_none
    end
  end

  // In a process that repeats
  always @(posedge clk) begin
    fork
      begin
        automatic cg c = new;
        @(posedge clk);
        $display("%0d", int'(c.get_inst_coverage()));
      end
    join_none
  end

  // In a variable of a class method
  class Cls;
    task show(cg c);
      $display("%0d", int'(c.get_inst_coverage()));
    endtask
  endclass
  Cls obj;
  cg held = new;
  initial begin
    obj = new;
    obj.show(held);
  end
endmodule
