// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  int count;
  int after;
  task body;
    begin : named
      randsequence(main)
        main: { ++count; disable named; ++after; } last;
        last: { ++after; };
      endsequence
      ++after;
    end
    ++count;
  endtask
endclass

// Disabled by its path from another instance, and from the same
module Sub (
    input int index
);
  int count;
  bit go;
  always @(posedge go) begin : named
    randsequence(main)
      main: { ++count; if (index == 1) disable t.sub1.named; } last;
      last: { ++count; if (index == 0) disable t.sub1.named; };
    endsequence
    count += 10;
  end
endmodule

module t;

  Sub sub0 (0);
  Sub sub1 (1);
  initial begin
    #1 sub0.go = 1;
    #1 sub1.go = 1;
    #1 `checkd(sub0.count, 12);
    `checkd(sub1.count, 1);
  end

  int iteration_count[3];
  for (genvar i = 0; i < 3; ++i) begin : gen_block
    initial begin : named
      randsequence(main)
        main: { ++iteration_count[i]; if (i == 1) disable named; } last;
        last: { ++iteration_count[i]; };
      endsequence
      iteration_count[i] += 10;
    end
  end
  initial begin
    #1 `checkd(iteration_count[0], 12);
    `checkd(iteration_count[1], 1);
    `checkd(iteration_count[2], 12);
  end

  int count;  // Statements that must execute
  int after;  // Statements after a disable, that must not execute

  function int in_function;
    begin : named
      randsequence(main)
        main: { ++count; disable named; ++after; } last;
        last: { ++after; };
      endsequence
      ++after;
    end
    return count;
  endfunction

  task in_task;
    randsequence(main)
      main: { ++count; disable in_task; ++after; } last;
      last: { ++after; };
    endsequence
    ++after;
  endtask

  // Disables all calls of the task
  task automatic in_task_delay(int delay);
    #1;
    if (delay == 2) #1;
    randsequence(main)
      main: { ++count; if (delay == 1) disable in_task_delay; ++after; };
    endsequence
    ++after;
  endtask

  bit clk;
  int clocked;
  always @(posedge clk) begin : clocked_block
    randsequence(main)
      main: { ++clocked; if (clocked == 13) disable clocked_block; } last;
      last: { ++clocked; };
    endsequence
    clocked += 10;
  end
  initial begin
    repeat (3) begin
      #1 clk = 1;
      #1 clk = 0;
    end
    `checkd(clocked, 25);
  end

  int input_value;
  int output_value;
  always_comb begin : comb_block
    automatic int value = input_value;
    output_value = 1;
    randsequence(main)
      main: { if (value == 1) disable comb_block; } last;
      last: { output_value = 2; };
    endsequence
    output_value += 10;
  end
  initial begin
    #1 `checkd(output_value, 12);
    input_value = 1;
    #1 `checkd(output_value, 1);
  end

  initial begin
    static Cls c = new;

    // Block around the randsequence
    begin : named
      randsequence(main)
        main: { ++count; disable named; ++after; } last;
        last: { ++after; };
      endsequence
      ++after;
    end
    `checkd(count, 1);

    // Body of a loop, so continues with the next iteration
    count = 0;
    for (int i = 0; i < 3; ++i) begin : iteration
      randsequence(main)
        main: { ++count; if (i != 1) disable iteration; } last;
        last: { count += 10; };
      endsequence
      count += 100;
    end
    `checkd(count, 113);

    // Two blocks, from a loop of the production
    count = 0;
    begin : outer
      begin : inner
        randsequence(main)
          main: {
            for (int i = 0; i < 9; ++i) begin
              ++count;
              if (count == 3) disable inner;
              if (count == 5) disable outer;
            end
          };
        endsequence
        ++after;
      end
      `checkd(count, 3);
      count += 1;
      randsequence(main)
        main: { ++count; if (count == 5) disable outer; } last;
        last: { ++after; };
      endsequence
      ++after;
    end
    `checkd(count, 5);

    // Recursive production, and production with a ref argument
    count = 0;
    begin : recursive
      randsequence(main)
        main: { ++count; } add(count);
        add(ref int r): { ++r; if (r == 6) disable recursive; } add(r);
      endsequence
      ++after;
    end
    `checkd(count, 6);

    // Block in the production
    count = 0;
    randsequence(main)
      main: { begin : own ++count; disable own; ++after; end ++count; } last;
      last: { ++count; };
    endsequence
    `checkd(count, 3);

    count = 0;
    `checkd(in_function(), 1);
    in_task;
    `checkd(count, 2);
    c.body;
    `checkd(c.count, 2);
    `checkd(c.after, 0);

    // With delays
    count = 0;
    begin : delayed
      #1;
      randsequence(main)
        main: { #1 ++count; disable delayed; ++after; } last;
        last: { ++after; };
      endsequence
      ++after;
    end
    `checkd(count, 1);
    `checkd($time, 2);

    count = 0;
    fork : forked
      begin
        randsequence(main)
          main: { ++count; #1 disable forked; ++after; } last;
          last: { ++after; };
        endsequence
        ++after;
      end
      #5 ++after;
    join
    `checkd(count, 1);
    `checkd($time, 3);

    // From a code block in a production of a join
    for (int i = 0; i < 50; ++i) begin
      count = 0;
      begin : joined
        randsequence(main)
          main: rand join disables other;
          disables: { ++count; disable joined; ++after; };
          other: { if (count != 0) ++after; };
        endsequence
        ++after;
      end
      `checkd(count, 1);
    end

    // From a fork in the production, ends all its processes
    count = 0;
    begin : around
      randsequence(main)
        main: {
          fork
            begin
              #1 ++count;
              disable around;
              ++after;
            end
            #5 ++after;
          join
          ++after;
        } last;
        last: { ++after; };
      endsequence
      ++after;
    end
    `checkd(count, 1);
    `checkd($time, 4);

    count = 0;
    fork
      in_task_delay(1);
      in_task_delay(2);
    join
    `checkd(count, 1);
    `checkd($time, 5);
    #10 `checkd(after, 0);

    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
