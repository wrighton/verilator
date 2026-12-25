// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Nothing of the process runs after a $finish in a production, the randsequence in a fork
module t;

  int shape;
  bit ended;

  task automatic in_task;
    fork
      begin
        randsequence(main)
          main: { ended = 1; $finish; `stop; } more;
          more: { `stop; };
        endsequence
        `stop;
      end
    join
    `stop;
  endtask

  initial begin
    if (!$value$plusargs("shape=%d", shape)) `stop;
    case (shape)
      0: begin
        fork
          begin
            randsequence(main)
              main: { ended = 1; $finish; `stop; } more;
              more: { `stop; };
            endsequence
            `stop;
          end
        join
        `stop;
      end
      1: begin
        in_task;
        `stop;
      end
      2: begin
        for (int i = 0; i < 3; ++i) begin
          fork
            begin
              randsequence(main)
                main: { if (i == 1) begin ended = 1; $finish; `stop; end };
              endsequence
            end
          join
        end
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
