// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkt(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0t exp=%0t\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An event read from an event array at an index out of range is null (IEEE 1800-2023 7.4.6),
// also at a constant index
class Cls;
  event a[3];
  event alias_ev;
  int idx = 23;
  event b[3];
  event gate;
  time gateSeen = 0;
  time gateNotSeen = 0;
  task gateWait();
    @(gate iff (a[idx] == null));
    gateSeen = $time;
  endtask
  time gateFuncSeen = 0;
  function bit isNull(event e);
    return e == null;
  endfunction
  task gateFuncWait();
    // verilator lint_off SIDEEFFECT
    @(gate iff isNull(a[idx]));
    // verilator lint_on SIDEEFFECT
    gateFuncSeen = $time;
  endtask
  task gateNotWait();
    @(gate iff a[idx]);
    gateNotSeen = $time;
  endtask
  time constSeen = 0;
  time idxSeen = 0;
  task idxWait();
    @(a[idx]);
    idxSeen = $time;
  endtask
  task constWait();
    // verilator lint_off SELRANGE
    @(a[5]);
    // verilator lint_on SELRANGE
    constSeen = $time;
  endtask
endclass

module t;
  initial begin
    Cls c;
    c = new;
    `checkd(c.a[c.idx] == null, 1'b1);
    `checkd(c.a[0] == null, 1'b0);
    c.idx = -1;
    `checkd(c.a[c.idx] == null, 1'b1);
    // Not wrapped to the width of the index of an element
    c.idx = 4;
    `checkd(c.a[c.idx] == null, 1'b1);
    c.idx = 5;
    `checkd(c.a[c.idx] == null, 1'b1);
    fork
      c.idxWait();
    join_none
    #1;
    foreach (c.a[i]) ->c.a[i];
    #1;
    `checkt(c.idxSeen, 0);
    c.alias_ev = c.a[c.idx];
    `checkd(c.alias_ev == null, 1'b1);
    fork
      c.constWait();
    join_none
    #1;
    foreach (c.a[i]) ->c.a[i];
    #1;
    `checkt(c.constSeen, 0);
    // An event read out of range as a value, in an index or a condition of what is waited on
    // or tested, is null
    c.idx = 23;
    #1;
    ->c.b[1];
    `checkd(c.b[(c.a[c.idx] == null) ? 1 : 0].triggered, 1'b1);
    fork
      c.gateWait();
      c.gateFuncWait();
      c.gateNotWait();
    join_none
    #1;
    ->c.gate;
    #1;
    `checkt(c.gateSeen, $time - 1);
    `checkt(c.gateFuncSeen, $time - 1);
    `checkt(c.gateNotSeen, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
