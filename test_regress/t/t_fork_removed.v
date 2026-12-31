// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forked processes with their own variables, in statements that are removed or repeated when
// unrolling loops

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module drivers #(
    parameter int N = 0
) (
    output int count
);
  initial begin
    // No iterations if N is 0
    for (int i = 0; i < N; ++i) begin
      fork
        automatic int k = i + 1;
        begin
          automatic int twice = k * 2;
          #1 count += twice;
        end
      join_none
    end
  end
endmodule

// Forked processes that are never reached, as they follow a jump, or their clock never changes
module unreached;
  bit clk = 0;
  always #3 clk = !clk;

  // Never rises
  wire stopped = clk && 1'b0;

  int never = 0;
  int reached = 0;

  function automatic int plus_1(int x);
    return x + 1;
  endfunction

  task automatic add(int x);
    #1 never += x;
  endtask

  task automatic returns;
    #1 return;
    fork
      begin
        automatic int k = reached + 1;
        #1 never += k;
      end
    join
  endtask

  always @(posedge stopped)
    fork
      never = #1 never + 1;
    join_none

  always @(posedge stopped) begin
    fork
      begin
        automatic int k = plus_1(reached);
        @(k) never += k;
        never = #1 k;
        wait (k == 3);
        repeat (k) @(posedge clk);
      end
    join_none
  end

  initial begin
    begin : block_none
      #1 disable block_none;
      fork
        begin
          automatic int k = plus_1(60);
          #1 never += k;
        end
        add(5);
      join_none
    end
    ++reached;
    begin : block_join
      @(posedge clk) disable block_join;
      fork
        begin
          automatic int k = plus_1(reached);
          #1 never += k;
        end
        #2 ++never;
      join
    end
    ++reached;
    for (int i = 0; i < 3; ++i) begin
      #1;
      if (i < 5) begin
        #1 continue;
      end
      fork
        begin
          automatic int k = i + 1;
          #1 never += k;
        end
      join_any
    end
    ++reached;
    for (int i = 0; i < 3; ++i) begin
      #1 break;
      fork
        begin
          automatic int k = i + 1;
          #1 never += k;
        end
      join
    end
    ++reached;
    // In a loop with a bound known only at run time
    for (int i = 0; i < reached; ++i) begin : iteration
      #1 disable iteration;
      fork
        begin
          automatic int k = i + 1;
          fork
            begin
              automatic int m = k;
              #1 never += m;
            end
          join_none
          #1;
        end
      join
    end
    ++reached;
    returns();
    ++reached;
    // With an event control, an intra-assignment delay, and a wait
    begin : block_timing
      #1 disable block_timing;
      fork
        begin
          automatic int k = reached;
          @(k) ++never;
        end
        begin
          automatic int k = reached;
          never = #1 k;
        end
        begin
          automatic int k = reached;
          wait (k == 3);
          ++never;
        end
      join_none
    end
    ++reached;
    #10;
    `checkd(reached, 7);
    `checkd(never, 0);
  end
endmodule

module t;
  unreached unreached ();

  int count_0;
  int count_3;
  drivers #(0) drivers_0 (.count(count_0));
  drivers #(3) drivers_3 (.count(count_3));

  int never = 0;
  int some = 0;
  initial begin
    repeat (0) begin
      fork
        begin
          automatic int k = count_3;
          never += k;
        end
      join_none
    end
    for (int i = 0; i < 4; ++i) begin
      // Only in one iteration
      if (i == 2) begin
        fork
          begin
            automatic int k = i * 10;
            #1 some += k;
          end
        join_none
      end
    end
    #3;
    `checkd(count_0, 0);
    `checkd(count_3, 12);
    `checkd(never, 0);
    `checkd(some, 40);
    #97;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
