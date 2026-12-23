// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A disable ends what executes its target at that time, not what enters the target again at once,
// when the disable ends the execution it waited for (IEEE 1800-2023 9.6.2)
module t;
  // The next iteration, with many finished processes of the block
  int n_loop_start = 0, n_loop_end = 0, t_loop = 0;
  initial begin : main_loop
    repeat (3) begin : b_loop
      ++n_loop_start;
      repeat (24) begin
        fork
          #1;
        join_none
      end
      #13 ++n_loop_end;
    end
    t_loop = int'($time);
  end

  // The next execution of a named fork
  int n_fork_start = 0, n_fork_end = 0, t_fork = 0;
  initial begin : main_fork
    repeat (3) begin
      fork : f_fork
        begin
          ++n_fork_start;
          repeat (24) begin
            fork
              #1;
            join_none
          end
          #13 ++n_fork_end;
        end
      join
    end
    t_fork = int'($time);
  end

  // Entered again after disabling it once more
  int n_again_start = 0, n_again_end = 0, t_again = 0;
  initial begin : main_again
    repeat (3) begin
      begin : b_again
        ++n_again_start;
        repeat (4) begin
          fork
            #1;
          join_none
        end
        #13 ++n_again_end;
      end
      if ($time == 20) disable main_again.b_again;
    end
    t_again = int'($time);
  end

  // Of several callers of a task, one disables it once more
  int n_task_start = 0, n_task_end = 0, n_callers = 0, t_task = 0;
  bit disabled = 1'b0;
  task automatic run_task();
    ++n_task_start;
    repeat (8) begin
      fork
        #1;
      join_none
    end
    #13 ++n_task_end;
  endtask
  initial begin
    for (int i = 0; i < 4; ++i) begin
      fork
        automatic int id = i;
        begin
          repeat (3) begin
            run_task();
            if ($time == 20 && id == 0 && !disabled) begin
              disabled = 1'b1;
              disable run_task;
            end
          end
          ++n_callers;
          t_task = int'($time);
        end
      join_none
    end
  end

  initial begin
    #20;
    disable main_loop.b_loop;
    disable main_fork.f_fork;
    disable main_again.b_again;
    disable run_task;
  end

  // Many executions of nested blocks, both disabled
  int n_outer_start = 0, n_outer_end = 0, n_inner_start = 0, n_inner_end = 0;
  bit done = 1'b0;
  initial begin : main_nested
    repeat (200) begin : outer
      ++n_outer_start;
      repeat (3) begin
        ++n_inner_start;
        begin : inner
          repeat (20) begin
            fork
              #1;
            join_none
          end
          #7 ++n_inner_end;
        end
      end
      #5 ++n_outer_end;
    end
    done = 1'b1;
  end

  // Each execution starts at once when a disable ends the one before, and the next disable ends it
  int n_next_start = 0, n_next_end = 0, t_next = 0;
  initial begin : main_next
    repeat (3) begin : b_next
      ++n_next_start;
      #50 ++n_next_end;
    end
    t_next = int'($time);
  end
  initial repeat (3) #20 disable main_next.b_next;

  // By a disable in a block nested in the target, with many finished processes of it
  int n_in_start = 0, n_in_inner = 0, n_in_end = 0, t_in = 0;
  initial begin : main_in
    repeat (4) begin : b_in
      ++n_in_start;
      repeat (24) begin
        fork
          #1;
        join_none
      end
      begin : b_in_inner
        #5;
        if (n_in_start == 2) disable main_in.b_in;
        #5 ++n_in_inner;
        if (n_in_start == 3) disable main_in.b_in.b_in_inner;
        #5;
      end
      ++n_in_end;
    end
    t_in = int'($time);
  end

  // By two processes in the same time step, which end one execution
  int n_two_start = 0, n_two_end = 0, t_two = 0;
  initial begin : main_two
    repeat (3) begin
      begin : b_two
        ++n_two_start;
        repeat (24) begin
          fork
            #1;
          join_none
        end
        #13 ++n_two_end;
      end
      #1;
    end
    t_two = int'($time);
  end
  initial #20 disable main_two.b_two;
  initial #20 disable main_two.b_two;

  // The same, where the second one may or may not find the next execution
  int n_race_start = 0, n_race_end = 0, n_race_disabled = 0, t_race = 0;
  initial begin : main_race
    repeat (5) begin
      begin : b_race
        ++n_race_start;
        repeat (24) begin
          fork
            #1;
          join_none
        end
        #13 ++n_race_end;
      end
      if ($time == 20) ++n_race_disabled;
    end
    t_race = int'($time);
  end
  initial #20 disable main_race.b_race;
  initial #20 disable main_race.b_race;

  // The next iteration, over many: each ends at its own time or at that of a disable
  int n_many_end = 0, n_many_disabled = 0, n_many_bad = 0, n_many_child = 0;
  int many_start;
  bit many_ended, many_done = 1'b0;
  initial begin : main_many
    repeat (400) begin
      many_start = int'($time);
      many_ended = 1'b0;
      begin : b_many
        repeat (24) begin
          fork
            #1 ++n_many_child;
          join_none
        end
        #13 many_ended = 1'b1;
      end
      if (many_ended) ++n_many_end;
      else ++n_many_disabled;
      if (int'($time) != (many_ended ? many_start + 13 : (many_start / 20 + 1) * 20)) begin
        ++n_many_bad;
      end
    end
    many_done = 1'b1;
  end
  initial while (!many_done) #20 disable main_many.b_many;

  // The one resumed disables the block again and forks, over many
  int n_redo_end = 0, n_redo_disabled = 0, n_redo_child = 0, n_redo_late = 0;
  bit redo_ended, redo_done = 1'b0;
  initial begin : main_redo
    repeat (300) begin
      redo_ended = 1'b0;
      begin : b_redo
        repeat (20) begin
          fork
            #1 ++n_redo_child;
          join_none
        end
        #13 redo_ended = 1'b1;
      end
      if (redo_ended) begin
        ++n_redo_end;
      end
      else begin
        ++n_redo_disabled;
        disable main_redo.b_redo;
        fork
          #2 ++n_redo_late;
        join_none
      end
    end
    redo_done = 1'b1;
  end
  initial while (!redo_done) #20 disable main_redo.b_redo;

  // Many calls of a task by several processes, one of which also forks a call when resumed
  int n_call = 0, n_call_bad = 0, n_call_disabled = 0, n_calls_done = 0;
  task automatic many_task(int delay, ref bit ended);
    repeat (6) begin
      fork
        #1;
      join_none
    end
    #(delay) ended = 1'b1;
  endtask
  task automatic call_many(int id);
    repeat (300) begin
      automatic int start = int'($time);
      automatic int delay = 3 + 2 * id;
      bit ended;
      ended = 1'b0;
      ++n_call;
      many_task(delay, ended);
      if (!ended) begin
        ++n_call_disabled;
        if (id == 1) begin
          fork
            begin
              bit unused;
              many_task(4, unused);
            end
          join_none
        end
      end
      if (int'($time) != (ended ? start + delay : (start / 50 + 1) * 50)) ++n_call_bad;
    end
    ++n_calls_done;
  endtask
  initial begin
    for (int i = 0; i < 4; ++i) begin
      fork
        automatic int id = i;
        call_many(id);
      join_none
    end
  end
  initial while (n_calls_done != 4) #50 disable many_task;

  initial begin
    while (!done) begin
      #17 disable main_nested.outer.inner;
      #19 disable main_nested.outer;
    end
    wait (many_done && redo_done && n_calls_done == 4);
    `checkd(n_loop_start, 3);
    `checkd(n_loop_end, 2);
    `checkd(t_loop, 33);
    `checkd(n_fork_start, 3);
    `checkd(n_fork_end, 2);
    `checkd(t_fork, 33);
    `checkd(n_again_start, 3);
    `checkd(n_again_end, 2);
    `checkd(t_again, 33);
    `checkd(n_task_start, 12);
    `checkd(n_task_end, 8);
    `checkd(n_callers, 4);
    `checkd(t_task, 33);
    `checkd(n_outer_start, 200);
    `checkd(n_outer_end, 100);
    `checkd(n_inner_start, 500);
    `checkd(n_inner_end, 300);
    `checkd(n_next_start, 3);
    `checkd(n_next_end, 0);
    `checkd(t_next, 60);
    `checkd(n_in_start, 4);
    `checkd(n_in_inner, 3);
    `checkd(n_in_end, 3);
    `checkd(t_in, 45);
    `checkd(n_two_start, 3);
    `checkd(n_two_end, 2);
    `checkd(t_two, 35);
    `checkd(n_race_start, 5);
    `checkd(n_race_end + n_race_disabled, 5);
    `checkd(n_race_disabled inside {1, 2}, 1'b1);
    `checkd(t_race, 20 + 13 * (n_race_end - 1));
    `checkd(n_many_end, 200);
    `checkd(n_many_disabled, 200);
    `checkd(n_many_bad, 0);
    `checkd(n_many_child, 9600);
    `checkd(n_redo_end, 150);
    `checkd(n_redo_disabled, 150);
    `checkd(n_redo_child, 6000);
    `checkd(n_redo_late, 150);
    `checkd(n_call, 1200);
    `checkd(n_call_bad, 0);
    `checkd(n_call_disabled > 0, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
