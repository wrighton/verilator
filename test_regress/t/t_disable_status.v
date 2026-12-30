// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on
// A process that runs on at once as another is ended sees all that the same
// disable, kill() or 'disable fork' ends as killed (IEEE 1800-2023 9.6.2, 9.7)

module t;
  localparam int FINISHED = 0;  // process::FINISHED
  localparam int KILLED = 4;  // process::KILLED
  int ran = 0;  // Statements run by processes after they were to be ended
  int awaited = 0;

  // A task disabled again by a caller of it that the first disable resumes
  process job_first;
  process job_second;
  task automatic job(input bit second);
    fork
      begin
        if (second) job_second = process::self();
        else job_first = process::self();
        #50 ++ran;
      end
    join_none
    #50 ++ran;
  endtask
  initial begin
    job(1'b0);
    `checkd($time, 5);
    `checkd(int'(job_first.status()), KILLED);
    `checkd(int'(job_second.status()), KILLED);
    disable job;
    `checkd(int'(job_second.status()), KILLED);
  end
  initial begin
    #1 job(1'b1);
    `checkd($time, 5);
  end
  initial begin
    #5 disable job;
    `checkd(int'(job_first.status()), KILLED);
    `checkd(int'(job_second.status()), KILLED);
  end

  // A block, with a child, disabled again from inside its own process
  process block_child;
  initial begin : main
    #100;
    begin : b
      fork
        begin
          block_child = process::self();
          #50 ++ran;
        end
      join_none
      #50 ++ran;
    end
    `checkd($time, 105);
    disable main.b;
    `checkd(int'(block_child.status()), KILLED);
  end
  initial #105 disable main.b;

  // kill() of a process with children that others joined and await
  process tree;
  process tree_first;
  process tree_second;
  initial begin
    #200;
    fork
      begin
        tree = process::self();
        fork
          begin
            tree_first = process::self();
            #50 ++ran;
          end
          begin
            tree_second = process::self();
            #50 ++ran;
          end
        join
        ++ran;
      end
    join
    `checkd($time, 205);
    `checkd(int'(tree.status()), KILLED);
    `checkd(int'(tree_first.status()), KILLED);
    `checkd(int'(tree_second.status()), KILLED);
  end
  initial begin
    #201 tree_second.await();
    `checkd($time, 205);
    ++awaited;
  end
  initial begin
    #205 tree.kill();
    `checkd(int'(tree_first.status()), KILLED);
    `checkd(int'(tree_second.status()), KILLED);
  end

  // 'disable fork' that resumes a process joined on one of two
  process fork_first;
  process fork_second;
  initial begin
    #300;
    fork
      begin
        fork
          begin
            fork_first = process::self();
            #50 ++ran;
          end
        join
        `checkd($time, 0);  // Itself ended, so never runs on
      end
      begin
        fork_second = process::self();
        #50 ++ran;
      end
      #5;
    join_any
    disable fork;
    `checkd(int'(fork_first.status()), KILLED);
    `checkd(int'(fork_second.status()), KILLED);
  end

  // What runs on at once calls the task anew, which is not ended, and ends others
  process again_child;
  process again_new;
  process other;
  int again_ends = 0;
  task automatic again(input bit anew);
    if (anew) again_new = process::self();
    else begin
      fork
        begin
          again_child = process::self();
          #50 ++ran;
        end
      join_none
    end
    #4;
    if (!anew) #50 ++ran;
    ++again_ends;
  endtask
  initial begin
    #400;
    fork
      begin
        other = process::self();
        #50 ++ran;
      end
    join_none
    again(1'b0);
    `checkd($time, 402);
    `checkd(int'(again_child.status()), KILLED);
    other.kill();
    disable again;
    again(1'b1);
    `checkd($time, 406);
    `checkd(int'(again_new.status() == process::KILLED), 0);
  end
  initial begin
    #402 disable again;
    `checkd(int'(other.status()), KILLED);
  end

  // One that ended before is not killed
  process done;
  initial begin
    #500;
    fork
      begin
        done = process::self();
        #1;
      end
    join
    done.kill();
    `checkd(int'(done.status()), FINISHED);
  end

  // One ended while it waits for a semaphore and a mailbox takes nothing
  semaphore sem = new(0);
  mailbox #(int) box = new;
  int got = 0;
  initial begin
    #600;
    begin : waits
      fork
        begin
          sem.get(1);
          ++ran;
        end
        begin
          int value;
          box.get(value);
          ++ran;
        end
      join
    end
  end
  initial begin
    #601 sem.get(1);
    `checkd($time, 606);
    box.get(got);
  end
  initial begin
    #605 disable waits;
    #1 sem.put(1);
    #1 box.put(7);
  end

  initial begin
    #700;
    `checkd(ran, 0);
    `checkd(awaited, 1);
    `checkd(again_ends, 1);
    `checkd(got, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
