// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A property 'or' of a boolean and an accept_on negated, whose attempts failing together would
// fail once, also with the accept_on in a nest of three aborts; or after an antecedent of
// variable length, whose attempts accepted together would fail once, also with a pass action
module t (
    input clk
);
  logic a, b, c, d, e, f;
  int n;
  assert property (@(posedge clk) not (a or sync_accept_on (e) (c ##1 b)));
  assert property (@(posedge clk) not (a or (sync_reject_on (d) (sync_accept_on (e) (sync_reject_on (f) (c ##1 b))))));
  assert property (@(posedge clk) e [-> 2] |-> (a or sync_accept_on (d) (b ##1 c)));
  assert property (@(posedge clk) e [-> 2] |-> (a or sync_accept_on (d) (b ##1 c))) ++n;
endmodule
