// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An instance of a covergroup with a clocking event, held by a variable of the module, and by
// others whose type is a typedef

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  bit clk = 0;
  always #5 clk = !clk;

  // At the posedges, from 5 on: 0 0 1 1 2 2 3 3
  int value = 0;
  always #20 ++value;

  // An instance sampled twice at an edge covers its bins too early
  covergroup cg @(posedge clk);
    option.per_instance = 1;
    option.at_least = 2;
    coverpoint value {bins b[4] = {[0 : 3]};}
  endgroup
  typedef cg cg_t;
  cg held = new;

  int done = 0;

  // Declared in a branch
  initial begin
    fork
      begin
        automatic cg_t c = held;
        #32 `checkd(int'(c.get_inst_coverage()), 25);
        ++done;
      end
    join_none
  end

  // In a loop
  initial begin
    for (int i = 0; i < 2; ++i) begin
      fork
        begin
          automatic cg_t c = held;
          #32 `checkd(int'(c.get_inst_coverage()), 25);
          ++done;
        end
      join_none
    end
  end

  // In a variable that a forked process may outlive
  initial begin
    automatic cg_t c = held;
    fork
      begin
        #32 `checkd(int'(c.get_inst_coverage()), 25);
        ++done;
      end
    join_none
  end

  // In a member, and in variables, of a class
  class Holder;
    cg_t m_c;
    task check();
      automatic cg_t copied = m_c;
      fork
        begin
          automatic cg_t forked = m_c;
          #32 `checkd(int'(forked.get_inst_coverage()), 25);
          ++done;
        end
      join
      `checkd(int'(copied.get_inst_coverage()), 25);
      ++done;
    endtask
  endclass
  Holder holder;
  initial begin
    holder = new;
    holder.m_c = held;
    holder.check();
  end

  // Sampled by the branch itself
  initial begin
    fork
      begin
        automatic cg_t c = new;
        c.sample();
        c.sample();
        #1 `checkd(int'(c.get_inst_coverage()), 25);
        ++done;
      end
    join_none
  end

  initial begin
    #39;
    `checkd(done, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
