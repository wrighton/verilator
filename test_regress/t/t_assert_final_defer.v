// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The action of a final deferred assertion runs in the Postponed region, with its arguments
// as when the assertion was evaluated, and only for the last evaluation of its process in a
// time step (IEEE 1800-2023 16.4.1)

package kill_pkg;
  int calls;
  function automatic void act_kill();
    ++calls;
    $assertcontrol(5, 8, 1);  // Kill final deferred assertions
    $assertcontrol(3, 8, 1);
  endfunction
endpackage

module sub #(
    parameter int DELAY = 1
);
  initial begin
    #DELAY;
    assert final (1) kill_pkg::act_kill();
  end
endmodule

class NbaBase;
  int n;
  virtual function void act();
    ++n;
  endfunction
endclass
class NbaDerived extends NbaBase;
  virtual function void act();
    n <= n + 10;
  endfunction
endclass
class Ready;
  virtual function bit ready();
    return 1'b1;
  endfunction
endclass

module t;
  // Test: a kill by a final action of one module does not remove the reports of others, which
  // matured with it
  sub #(.DELAY(10)) two1 ();
  sub #(.DELAY(10)) two2 ();
  // Test: as above, with three modules
  sub #(.DELAY(20)) three1 ();
  sub #(.DELAY(20)) three2 ();
  sub #(.DELAY(20)) three3 ();

  int killed_reports;
  function automatic void killed_report();
    ++killed_reports;
  endfunction
  int state;
  int seen_state;
  int seen_arg;
  int reports;
  function automatic void show(int arg);
    seen_state = state;
    seen_arg = arg;
    ++reports;
  endfunction

  logic g = 0;
  int glitch_reports;
  function automatic void glitch();
    ++glitch_reports;
  endfunction
  always_comb assert final (!g) else glitch();

  string text;
  int nba_writes;
  function automatic void nba_write();
    nba_writes <= nba_writes + 1;
  endfunction
  int nba_deep;
  function automatic void nba_inner();
    nba_deep <= nba_deep + 1;
  endfunction
  function automatic void nba_outer();
    nba_inner();
  endfunction
  event nba_event;
  int nba_events;
  function automatic void nba_trigger();
    ->>nba_event;
  endfunction
  always @(nba_event) ++nba_events;
  NbaBase nba_obj;
  NbaDerived nba_derived;
  Ready ready_obj;
  int phase;
  int seen_phase;
  function automatic void see_phase();
    seen_phase = phase;
  endfunction

  initial begin
    // Test: the action runs after the process has moved on, with the argument value when made
    #1;
    state = 1;
    assert final (1) show(state);
    state = 2;
    `checkd(reports, 0);
    #1;
    `checkd(reports, 1);
    `checkd(seen_state, 2);
    `checkd(seen_arg, 1);
    // Test: a failure that a later evaluation in the time step clears is not reported
    g = 1;
    g = 0;
    #1;
    `checkd(glitch_reports, 0);
    g = 1;
    #1;
    `checkd(glitch_reports, 1);
    // Test: %m names the assertion
    begin : blk
      labeled : assert final (1) $sformat(text, "%m");
    end
    #1;
    `checks(text, "t.blk.labeled");
    #6;
    `checkd(kill_pkg::calls, 2);
    #10;
    `checkd(kill_pkg::calls, 5);
    // Test: a kill by an observed deferred action, in the Reactive region, removes a pending
    // final report
    assert final (1) killed_report();
    assert #0 (1) kill_pkg::act_kill();
    #1;
    `checkd(killed_reports, 0);
    `checkd(kill_pkg::calls, 6);
    // Test: an action calling a subroutine making a nonblocking assignment, which the
    // Postponed region cannot make, runs at once
    assert final (0)
    else nba_write();
    // Test: as does one making a nonblocking event trigger
    assert final (0)
    else nba_trigger();
    // Test: as does one calling a subroutine that calls one making it
    assert final (0)
    else nba_outer();
    // Test: as may one calling a virtual method, whose override makes one
    nba_derived = new;
    nba_obj = nba_derived;
    assert final (0)
    else nba_obj.act();
    #1;
    `checkd(nba_writes, 1);
    `checkd(nba_events, 1);
    `checkd(nba_deep, 1);
    `checkd(nba_obj.n, 10);
    // Test: a virtual method called by the condition, evaluated at once, leaves the action in
    // the Postponed region
    ready_obj = new;
    phase = 1;
    assert final (ready_obj.ready()) see_phase();
    phase = 2;
    `checkd(seen_phase, 0);
    #1;
    `checkd(seen_phase, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Test: in a final procedure, after which no Postponed region runs, the action is not lost
  int final_reports;
  function automatic void final_report();
    ++final_reports;
  endfunction
  final begin
    assert final (0)
    else final_report();
    `checkd(final_reports, 1);
  end
endmodule
