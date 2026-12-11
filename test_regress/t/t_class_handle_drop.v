// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An object stays alive while a method of it, or a task bound by reference to a property of it,
// runs, also when the last handle to it is dropped meanwhile, and lives on when a method of it
// takes a handle to it again after dropping the last one

class Node;
  static Node s_node;
  int m_v;
  Node m_next;
  function new(int v);
    m_v = v;
  endfunction
  // Drops the last handle to this object, then reads it
  function int drop_and_read();
    s_node = null;
    return m_v;
  endfunction
  // Reads this object after a wait, while the last handle to it is dropped
  task read_later(output int v);
    #2;
    v = m_v;
  endtask
endclass

class Job;
  static Job s_pending[$];
  static Job s_done[$];
  static Job s_job;
  static Job s_other;
  int m_v;
  function new(int v);
    m_v = v;
  endfunction
  // Moves this job from the pending queue, holding the last handle to it, to the done queue
  function void finish();
    s_pending.delete(0);
    s_done.push_back(this);
  endfunction
  static function void drop_job();
    // verilator no_inline_task
    s_job = null;
  endfunction
  // Drops the last handle to this job, then takes it again
  function void retake();
    drop_job();
    s_job = this;
  endfunction
  static function void drop_other();
    // verilator no_inline_task
    s_other = null;
  endfunction
  // Likewise, through the other handle
  function void retake_other();
    drop_other();
    s_other = this;
  endfunction
  // Drops the last handle to this job, and returns one
  function Job drop_and_return();
    drop_other();
    return this;
  endfunction
endclass

class Filler;
  int m_v;
  function new(int v);
    m_v = v;
  endfunction
endclass

class Worker;
  task wait_ref(ref int r, output int v);
    #5;
    v = r;
    r = 99;
  endtask
  task wait_const_ref(const ref int r, output int v);
    #5;
    v = r;
  endtask
endclass

module t;
  Filler fillers[$];
  Worker w;
  mailbox #(int) mb;

  task automatic wait_ref(ref int r, output int v);
    #5;
    v = r;
    r = 99;
  endtask

  task automatic wait_ref_called(ref int r, output int v);
    // verilator no_inline_task
    #5;
    v = r;
    r = 99;
  endtask

  // Drops the last handle to the node soon, then makes objects that may take its memory
  task automatic drop_soon();
    fork
      begin
        #1;
        Node::s_node = null;
        #1;
        for (int i = 0; i < 64; ++i) begin
          Filler f;
          f = new(i);
          fillers.push_back(f);
        end
      end
    join_none
  endtask

  function automatic void check_fillers();
    foreach (fillers[i]) `checkd(fillers[i].m_v, i);
    fillers.delete();
  endfunction

  // A method drops the last handle to its object, then reads the object
  initial begin
    Node::s_node = new(5);
    `checkd(Node::s_node.drop_and_read(), 5);
    `checkd(Node::s_node == null, 1);
  end

  // A list walk drops the last handle to each node it leaves
  initial begin
    Node head;
    int n;
    #10;
    n = 0;
    head = new(1);
    head.m_next = new(2);
    head.m_next.m_next = new(3);
    while (head != null) begin
      n += head.m_v;
      head = head.m_next;
    end
    `checkd(n, 6);
  end

  // A task of the object waits while another process drops the last handle to it
  initial begin
    int v;
    #20;
    Node::s_node = new(9);
    drop_soon();
    Node::s_node.read_later(v);
    `checkd(v, 9);
    #5 check_fillers();
  end

  // Tasks wait bound by reference to a property of the object while the last handle to it is
  // dropped
  initial begin
    int v;
    w = new;
    #30;
    Node::s_node = new(7);
    drop_soon();
    wait_ref(Node::s_node.m_v, v);
    `checkd(v, 7);
    check_fillers();
    #10;
    Node::s_node = new(4);
    drop_soon();
    wait_ref_called(Node::s_node.m_v, v);
    `checkd(v, 4);
    check_fillers();
    #10;
    Node::s_node = new(8);
    drop_soon();
    w.wait_ref(Node::s_node.m_v, v);
    `checkd(v, 8);
    check_fillers();
    #10;
    Node::s_node = new(6);
    drop_soon();
    w.wait_const_ref(Node::s_node.m_v, v);
    `checkd(v, 6);
    check_fillers();
  end

  // A mailbox gets into a property of the object while the last handle to it is dropped
  initial begin
    #80;
    mb = new;
    Node::s_node = new(0);
    drop_soon();
    fork
      #5 mb.put(11);
    join_none
    mb.get(Node::s_node.m_v);
    check_fillers();
  end

  // A method of a job takes a handle to it again after dropping the last one
  initial begin
    Job j;
    #100;
    j = new(3);
    Job::s_pending.push_back(j);
    j = null;
    Job::s_pending[0].finish();
    Job::s_job = new(4);
    Job::s_job.retake();
    Job::s_other = new(5);
    j = Job::s_other.drop_and_return();
    // Also when it drops the handle again
    Job::s_other = new(6);
    Job::s_other.retake_other();
    Job::s_other = null;
    #1;
    drop_soon();
    #2 check_fillers();
    `checkd(Job::s_done[0].m_v, 3);
    `checkd(Job::s_job.m_v, 4);
    `checkd(j.m_v, 5);
  end

  initial begin
    #110;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
