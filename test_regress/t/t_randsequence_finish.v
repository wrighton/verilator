// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// No statement of a production after its $finish is executed
class Cls;
  int count;
  task body(ref bit ended);
    randsequence(main)
      main: { ++count; } last;
      last: { ended = 1; $finish; `stop; } main;
    endsequence
  endtask
endclass

module t;

  int shape;
  int count;
  bit ended;

  task in_task;
    while (count < 100) begin
      randsequence(main)
        main: step { ++count; };
        step: { ++count; if (count == 5) begin ended = 1; $finish; `stop; end };
      endsequence
    end
  endtask

  task in_task_delay;
    forever begin
      randsequence(main)
        main: step { ++count; };
        step: { #1 ++count; if (count == 5) begin ended = 1; $finish; `stop; end };
      endsequence
      #1;
    end
  endtask

  function int in_function;
    randsequence(main)
      main: { repeat (9) begin ++count; if (count == 5) begin ended = 1; $finish; `stop; end end `stop; };
    endsequence
    return count;
  endfunction

  // Nor anything else of the process, where it can wait
  task in_task_after;
    randsequence(main)
      main: { ended = 1; $finish; #1 `stop; } more;
      more: { `stop; };
    endsequence
    `stop;
  endtask

  // A loop of the production around the $finish, and a loop around the randsequence
  task in_task_inner;
    repeat (9) begin
      randsequence(main)
        main: { repeat (9) begin ++count; if (count == 5) begin ended = 1; $finish; `stop; end end `stop; } more;
        more: { `stop; };
      endsequence
      `stop;
    end
  endtask

  // Recursive, so not inlined
  task automatic in_recursion;
    randsequence(main)
      main: { count = 1; } more(5);
      more(int limit): { ++count; if (count == limit) begin ended = 1; $finish; `stop; end } more(limit);
    endsequence
  endtask

  initial begin
    static Cls c = new;
    if (!$value$plusargs("shape=%d", shape)) `stop;
    case (shape)
      0: in_task;
      1: in_task_delay;
      2: count = in_function();
      3: in_recursion;
      4: c.body(ended);
      5: begin
        repeat (9) begin
          randsequence(main)
            main: { ++count; if (count == 5) begin ended = 1; $finish; `stop; end };
          endsequence
        end
      end
      6: begin
        fork
          begin
            randsequence(main)
              main: { #1 ended = 1; $finish; `stop; };
            endsequence
          end
        join
      end
      7: begin
        in_task_after;
        `stop;
      end
      8: begin
        in_task_inner;
        `stop;
      end
      default: `stop;
    endcase
  end

  final begin
    `checkd(ended, 1);
    $write("*-* All Finished *-*\n");
  end

endmodule
