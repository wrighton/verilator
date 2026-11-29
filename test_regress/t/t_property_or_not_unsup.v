// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  bit a, b, c, d, e, g;

  // A 'not' of a sequence, or of an implication of more than one tick
  assert property (@(posedge clk) (not (c ##0 b)) or g);
  assert property (@(posedge clk) (not (a ##1 b)) or d);
  assert property (@(posedge clk) g or (not (c |=> b)));
  assert property (@(posedge clk) (e |-> b) or (not (c ##1 d)));
  // Beside a sequence or an implication of more than one tick
  assert property (@(posedge clk) (e ##1 b) or (not (c |-> b)));
  assert property (@(posedge clk) (not (c |-> b)) or (e ##1 b));
  assert property (@(posedge clk) (e ##1 b) and (not (c |-> b)));
  assert property (@(posedge clk) ((!a) ##1 b) or (not (c |-> d)));
  assert property (@(posedge clk) (a ##1 (!b)) or (not (c |-> d)));
  assert property (@(posedge clk) ((!a) ##1 b) and (not (c |-> d)));
  assert property (@(posedge clk) (e |=> b) or (not (c |-> b)));
  assert property (@(posedge clk) (e |=> b) and (not (c |-> b)));
  assert property (@(posedge clk) (e |-> (b ##1 d)) or (not (c |-> b)));
  // Beside a sequence 'or' or 'and' of booleans in an 'or', or nested in another 'or'
  assert property (@(posedge clk) (a or e) or (not (c |-> d)));
  assert property (@(posedge clk) g or ((not (c |-> b)) or (not (d |-> e))));
  assert property (@(posedge clk) (not (c |-> b)) or ((not g) or d));
  assert property (@(posedge clk) d or ((e |-> b) or (not (c |-> b))));
  assert property (@(posedge clk) d |=> ((a ##1 b) or (not (c |-> d))));
  // These hold on every attempt, which the lowering gets right only by chance
  assert property (@(posedge clk) (not (a ##1 b)) or a);
  assert property (@(posedge clk) ((e [* 3]) or (d [* 1])) or
                   (((a ##0 c) ##2 (b ##2 d)) or (not (d [* 2]))));
endmodule
