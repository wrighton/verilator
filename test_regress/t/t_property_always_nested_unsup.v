// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);

  logic a, b, abrt;
  int g = 3;
  function automatic int of_a();
    return int'(a);
  endfunction
  function automatic int of_g();
    return g;
  endfunction
  function automatic int counted(int n);
    int sum = 0;
    for (int i = 0; i < n; ++i) sum += 1;
    return sum;
  endfunction

  // An unbounded always is supported as a whole property or consequent only
  assert property (@(posedge clk) (always [0:$] a) and b);
  assert property (@(posedge clk) (always [0:$] a) or b);
  assert property (@(posedge clk) b or (always [0:$] a));
  assert property (@(posedge clk) sync_reject_on (abrt) (a and always [1:$] b));
  assert property (@(posedge clk) not always [0:$] a) $info;
  assert property (@(posedge clk) a |-> not always [0:$] b) $info;
  assert property (@(posedge clk) accept_on (abrt) (a |-> always [0:$] b));
  assert property (@(posedge clk) reject_on (abrt) (a |-> always [0:$] b));
  assert property (@(posedge clk) (a |-> always [0:$] b) and (abrt |-> always [0:$] b));
  assert property (@(posedge clk) (a |-> always [1:$] b) and abrt);
  assert property (@(posedge clk) (a |-> always [0:$] b) or abrt);
  assert property (@(posedge clk) a |-> (abrt |-> always [0:$] b));
  assert property (@(posedge clk) a |=> (abrt |-> always [0:$] b));
  assert property (@(posedge clk) if (a) always [0:$] b else abrt);
  assert property (@(posedge clk) case (a) 1'b1: always [0:$] b; default: abrt; endcase);
  // Nor under an operator of an operand not constant
  assert property (@(posedge clk) ($random == 1) or always [0:$] a);
  assert property (@(posedge clk) ($urandom == 1) or always [0:$] a);
  assert property (@(posedge clk) (of_a() == 1) or always [0:$] a);
  assert property (@(posedge clk) (of_g() == 4) or always [0:$] a);
  assert property (@(posedge clk) (counted(1000000) == 1) or always [0:$] a);
  // Nor an always of a true operand, with a pass action
  assert property (@(posedge clk) (always [0:$] 1'b1) or b) $info;
  // Nor under an operator with an x operand, which is false only as a condition
  assert property (@(posedge clk) 1'bx or (always [0:$] a));
  // Also without a range
  assert property (@(posedge clk) (always a) and b);
  assert property (@(posedge clk) (always a) or b);
  assert property (@(posedge clk) not always a);
  assert property (@(posedge clk) a |-> not always b);
  assert property (@(posedge clk) (a |-> always b) or abrt);
  assert property (@(posedge clk) a |=> (abrt |-> always b));
  assert property (@(posedge clk) 1'bx or (always a));
  // Nor around a goto repetition, or in an instance of a property
  assert property (@(posedge clk) b [= 1] |-> always a);
  property p_imp;
    b |-> always a;
  endproperty
  property p_inst;
    p_imp;
  endproperty
  assert property (@(posedge clk) p_inst);
  // Nor in a procedural concurrent assertion
  always @(posedge clk) assert property (b |-> always a);

endmodule
