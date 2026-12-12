// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An event control whose index has side effects tests and clears the fired state of the event
// selected by one evaluation of the index, so one trigger wakes it once (IEEE 1800-2023 15.5.2).
// Each case triggers in its own time step.

class Keys;
  int keys[$];
endclass

class Ev;
  event ev;
endclass

module t;
  // Static wait
  event sq[int];
  int skeys[$];
  int swoke = 0;
  always @(sq[skeys.pop_front()]) ++swoke;
  initial begin
    #1;
    skeys = {1, 0, 0, 0, 1, 0, 1, 0};
    ->sq[1];
    #1;
    `checkd(swoke, 1);
  end

  // Dynamic wait
  event dq[int];
  int dkeys[$];
  int dwoke = 0;
  initial begin
    forever begin
      @(dq[dkeys.pop_front()]);
      ++dwoke;
    end
  end
  initial begin
    #3;
    dkeys = {1, 0, 0, 1, 0, 0, 0, 0};
    ->dq[1];
    #1;
    `checkd(dwoke, 1);
  end

  // Static wait, the index read through a class handle, null at first
  event hq[int];
  Keys h;
  int hwoke = 0;
  always @(hq[h.keys.pop_front()]) ++hwoke;
  initial begin
    #5;
    h = new;
    h.keys = {1, 0, 0, 0, 1, 0, 1, 0};
    ->hq[1];
    #1;
    `checkd(hwoke, 1);
  end

  // Static wait on an event member of a class handle selected by the index
  Ev ha[int];
  int hakeys[$];
  int hawoke = 0;
  always @(ha[hakeys.pop_front()].ev) ++hawoke;
  initial begin
    ha[0] = new;
    ha[1] = new;
    #7;
    hakeys = {1, 0, 0, 0, 1, 0, 1, 0};
    ->ha[1].ev;
    #1;
    `checkd(hawoke, 1);
  end

  // Static waits, the index read through a class handle that stays null, so the index is not
  // evaluated and the event is neither tested nor cleared, nor its element created
  event nq[int];
  event nq2[int];
  Keys hn;
  int nwoke = 0;
  always @(nq[hn.keys.pop_front()]) ++nwoke;
  always @(nq2[hn.keys.pop_front()]) ++nwoke;
  initial begin
    #9;
    ->nq[0];
    #1;
    `checkd(nwoke, 0);
    `checkd(nq2.num(), 0);
  end

  initial begin
    #11;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
