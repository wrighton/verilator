// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Waits on an event of an element of a fixed array of class handles selected by a 1-bit index,
// so with no '?:' from V3Unknown, through a conditional cast written in the source, of the form
// V3Unknown makes, comparing unwritten arguments with each comparison: the event is read in
// place, so each wait waits for the next fire (IEEE 1800-2023 9.4.2)

class Item;
  event e;
endclass

class ItemWaiter;
  Item m_items[2];
  int m_times[$];
  task run(bit k, int a, int b, int unsigned ua, int unsigned ub);
    @(Item'((ub >= ua) ? m_items[k] : null).e);
    m_times.push_back(int'($time));
    @(Item'((b >= a) ? m_items[k] : null).e);
    m_times.push_back(int'($time));
    @(Item'((ua <= ub) ? m_items[k] : null).e);
    m_times.push_back(int'($time));
    @(Item'((a <= b) ? m_items[k] : null).e);
    m_times.push_back(int'($time));
    @(Item'((ub > ua) ? m_items[k] : null).e);
    m_times.push_back(int'($time));
    @(Item'((b > a) ? m_items[k] : null).e);
    m_times.push_back(int'($time));
    @(Item'((ua < ub) ? m_items[k] : null).e);
    m_times.push_back(int'($time));
    @(Item'((a < b) ? m_items[k] : null).e);
    m_times.push_back(int'($time));
  endtask
endclass

module t;
  initial begin
    automatic ItemWaiter iw = new;
    iw.m_items[0] = new;
    iw.m_items[1] = new;
    fork
      iw.run(1, 0, 1, 0, 1);
    join_none
    #8 ->iw.m_items[1].e;
    repeat (7) #7 ->iw.m_items[1].e;  // At 15, 22, ..., 57
    #1;
    `checkd(iw.m_times.size(), 8);
    foreach (iw.m_times[i]) `checkd(iw.m_times[i], 8 + 7 * i);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
