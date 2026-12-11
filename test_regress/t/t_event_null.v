// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Null events (IEEE 1800-2023 6.17, 15.5.3, 15.5.5.1-3)

class Cls;
  event m_empty = null;
  event m_e;
  event m_f;
  event m_g;
  event m_evs[4];
  int m_k = 5;
  event m_x;
  int m_wakes = 0;
  int m_either_wakes = 0;

  task automatic wait_on_e();
    @(m_e);
    m_wakes += 1;
  endtask

  task automatic wait_on_empty();
    @(m_empty);
  endtask

  task automatic wait_on_either();
    @(m_empty or m_g);
    m_either_wakes += 1;
  endtask

  // Reads of an event right after it is assigned null
  function void check_assigned();
    event le = null;
    event le2;
    bit same[3];
    le2 = le;
    same[0] = le2 == m_g;
    same[1] = m_g != le2;
    same[2] = le == le2;
    `checkd(same[0], 0);
    `checkd(same[1], 1);
    `checkd(same[2], 1);
    `checkd(le == null, 1);
    `checkd(le.triggered, 0);
    m_x = null;
    `checkd(m_x == null, 1);
    `checkd(m_x != null, 0);
    `checkd(m_x.triggered, 0);
    `checkd(m_x == m_empty, 1);
    `checkd(m_g == m_x, 0);
  endfunction

  task check();
    // A variable declared null has no synchronization object
    `checkd(m_empty == null, 1);
    `checkd(m_empty != null, 0);
    `checkd(m_empty === null, 1);
    `checkd(m_empty !== null, 0);
    `checkd(null == m_empty, 1);
    `checkd(m_empty ? 1 : 0, 0);
    `checkd(m_empty.triggered, 0);
    // A variable declared without an initializer has one
    `checkd(m_e == null, 0);
    `checkd(m_e != null, 1);
    `checkd(m_e ? 1 : 0, 1);
    // As a Boolean value, an event is false if null
    `checkd(!m_empty, 1);
    `checkd(m_empty && 1'b1, 0);
    `checkd(m_empty || 1'b0, 0);
    `checkd(!m_e, 0);
    `checkd(m_e && 1'b1, 1);
    // Events are equal when they refer to the same synchronization object
    `checkd(m_e == m_f, 0);
    `checkd(m_e != m_f, 1);
    m_g = m_e;
    `checkd(m_g == m_e, 1);
    `checkd(m_g === m_e, 1);
    `checkd(m_g !== m_e, 0);
    // Triggering a null event has no effect
    m_f = m_e;
    ->m_empty;
    `checkd(m_empty.triggered, 0);
    `checkd(m_f.triggered, 0);
    // A wait already started on an event keeps waiting on it when its variable is assigned
    // null, and an alias of the event is not affected
    fork
      wait_on_e();
    join_none
    #1 m_e = null;
    #1 `checkd(m_wakes, 0);
    ->m_g;
    `checkd(m_e == null, 1);
    `checkd(m_g == null, 0);
    `checkd(m_e == m_g, 0);
    `checkd(m_g.triggered, 1);
    `checkd(m_e.triggered, 0);
    #1 `checkd(m_wakes, 1);
    check_assigned();
    // A null event assigned compares equal to another null one
    m_f = null;
    `checkd(m_e == m_f, 1);
    // An event read at an index out of range is null, and triggering it has no effect
    `checkd(m_evs[m_k] == null, 1);
    `checkd(m_evs[m_k] ? 1 : 0, 0);
    `checkd(m_evs[m_k].triggered, 0);
    `checkd(m_evs[1] == null, 0);
    m_f = m_evs[m_k];
    `checkd(m_f == null, 1);
    m_f = m_evs[0];
    ->m_evs[m_k];
    `checkd(m_f.triggered, 0);
    // Also at a constant index
    // verilator lint_off SELRANGE
    `checkd(m_evs[4].triggered, 0);
    `checkd(m_evs[4] == null, 1);
    // verilator lint_on SELRANGE
    for (int i = 0; i < 5; ++i) begin
      `checkd(m_evs[i].triggered, 0);
    end
    // A wait on a null event starts, whatever its outcome
    fork
      wait_on_empty();
    join_none
    // A wait on events of which one is null wakes on a trigger of another
    fork
      wait_on_either();
    join_none
    #1;
    ->m_g;
    #1 `checkd(m_either_wakes, 1);
  endtask
endclass

// Events of queues, dynamic arrays and associative arrays read past the end, or at a key not
// stored, are null (IEEE 1800-2023 7.4.6)

class Containers;
  event m_q[$];
  event m_da[];
  event m_aa[int];
  event m_qa[$][2];
  event m_aaa[int][2];
  event m_f;
  int m_k = 5;

  task check();
    m_da = new[2];
    m_q.push_back(m_f);
    `checkd(m_q[m_k] == null, 1);
    `checkd(m_da[m_k] == null, 1);
    `checkd(m_aa[m_k] == null, 1);
    `checkd(m_q[m_k].triggered, 0);
    `checkd(m_da[m_k].triggered, 0);
    `checkd(m_aa[m_k].triggered, 0);
    `checkd(m_q[0] == m_f, 1);
    `checkd(m_da[1] == null, 0);
    // Such a read assigned and triggered triggers no other read
    m_aa[7] = m_aa[9];
    `checkd(m_aa[7] == null, 1);
    ->m_aa[7];
    `checkd(m_aa[100].triggered, 0);
    m_f = m_q[m_k];
    ->m_f;
    `checkd(m_q[m_k+1].triggered, 0);
    // Likewise for each event of an unpacked array read so
    `checkd(m_qa[m_k][0] == null, 1);
    `checkd(m_aaa[m_k][1] == null, 1);
    m_f = m_qa[9][0];
    ->m_f;
    `checkd(m_qa[10][0].triggered, 0);
    m_f = m_aaa[9][1];
    ->m_f;
    `checkd(m_aaa[10][1].triggered, 0);
    // Triggering an element not stored makes a new event
    ->m_aa[3];
    `checkd(m_aa[3] == null, 0);
    `checkd(m_aa[3].triggered, 1);
    `checkd(m_aa[4].triggered, 0);
  endtask
endclass

module t;
  initial begin
    Cls c;
    c = new;
    c.check();
    begin
      Containers k;
      k = new;
      k.check();
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
