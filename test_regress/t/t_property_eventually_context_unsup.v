// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic a, b, c, r;
  property p_abort;
    sync_reject_on (r) (s_eventually b);
  endproperty
  property p_wrap;
    p_abort;
  endproperty
  property p_next;
    a |=> s_eventually b;
  endproperty
  property p_next_wrap;
    p_next;
  endproperty
  // An s_eventually as an operand of a property expression, reported where Verilator does not
  // take its outcome as an operand
  assert property (@(posedge clk) sync_reject_on (r) (s_eventually b));
  assert property (@(posedge clk) a |-> sync_accept_on (r) (s_eventually b));
  assert property (@(posedge clk) a |-> reject_on (r) (s_eventually b));
  assert property (@(posedge clk) a iff (s_eventually b));
  assert property (@(posedge clk) a |=> s_eventually b);
  assert property (@(posedge clk) a ##1 b |-> s_eventually c);
  assert property (@(posedge clk) (s_eventually b) or c);
  assert property (@(posedge clk) if (a) s_eventually b else s_eventually c);
  assert property (@(posedge clk) p_wrap);
  always @(posedge clk) assert property (sync_reject_on (r) (s_eventually b));
  // Also of an operator over several, each whose outcome it depends on, also of one twice
  assert property (@(posedge clk) (s_eventually b) iff (s_eventually c));
  assert property (@(posedge clk) not ((s_eventually b) iff (s_eventually c)));
  assert property (@(posedge clk) (s_eventually b) iff (s_eventually b));
  assert property (@(posedge clk) (s_eventually b) and (s_eventually c));
  assert property (@(posedge clk) (s_eventually b) or (s_eventually b));
  // Not reported: as the property, through an implication and 'not', also through a named
  // property, and where its outcome is not used
  assert property (@(posedge clk) s_eventually b);
  assert property (@(posedge clk) a |-> (b |-> not s_eventually c));
  assert property (@(posedge clk) if (a) s_eventually b);
  assert property (@(posedge clk) sync_accept_on (1'b1) (s_eventually b));
  assert property (@(posedge clk) if (1'b0) sync_reject_on (r) (s_eventually b));
  assert property (@(posedge clk) a |-> sync_reject_on (r) (1 s_until b));
  assert property (@(posedge clk) p_next_wrap);
endmodule
